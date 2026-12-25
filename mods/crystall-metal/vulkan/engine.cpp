// Crystall Vulkan: draws Minecraft directly with Vulkan, without OpenGL in between. The counterpart of
// ../native/crystall_metal.mm for Android; the Java side is the same and does not know which of the two it talks to.
//
// How it works: the game thread only writes small commands into memory (see Recorder.java). A second thread, below, reads
// them and does the actual work, so the game never waits for the driver.
//
// Coordinates: everything is kept the way OpenGL does it, row 0 of every render target is the bottom of the picture. Vulkan's
// y goes the other way than OpenGL's and its pictures start at the top: together that is the same thing, nothing has to be
// turned around. Only presenting does.
//
// Copyright (C) 2026 Nichtpino1. GPL-3.0-or-later, see LICENSE in the repository.
#include "base.h"
#include "formats.h"
#include "shaders.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <dlfcn.h>
#include <functional>
#include <jni.h>
#include <map>
#include <mutex>
#include <pthread.h>
#include <string>
#include <sys/stat.h>
#include <unistd.h>
#include <unordered_map>
#include <vector>

#define JFN(ret, name) extern "C" JNIEXPORT ret JNICALL Java_net_crystall_metal_CM_##name

PFN_vkGetInstanceProcAddr vkGetInstanceProcAddr;
#define DEFINE(f) PFN_##f f;
GLOBAL_FUNCTIONS(DEFINE)
INSTANCE_FUNCTIONS(DEFINE)
DEVICE_FUNCTIONS(DEFINE)

static const int MAX_NAMES = 512;
static const int MAX_COLORS = 8;
static const int MODE_FAN = 100;
static const int MAX_SLOTS = 64;

static VkInstance instance;
static VkPhysicalDevice gpu;
static VkPhysicalDeviceProperties props;
static VkPhysicalDeviceFeatures has;
static VkDevice dev;
static VkQueue queue;
static uint32_t family;
static VmaAllocator vma;
static VkPipelineCache pipelineCache;

static void check(VkResult r, const char *what) {
    static std::atomic<int> told{0};
    if (r < 0 && told++ < 20) LOG("%s: error %d", what, r);
}

// ---------------------------------------------------------------- objects

// Memory of a buffer. The graphics chip and the CPU use the same one, as every phone has only one kind
struct Mem {
    VkBuffer b = VK_NULL_HANDLE;
    VmaAllocation a = nullptr;
    uint8_t *p = nullptr;
    uint64_t cap = 0;
    bool read = false;
    VkDescriptorSet vertices = VK_NULL_HANDLE;  // for shaders that read the vertices as plain memory
    VkDescriptorPool verticesPool = VK_NULL_HANDLE;
};

struct Buf {
    Mem *m;
    uint64_t size;
    uint32_t usage;
    uint64_t lastUse = 0;     // last frame that reads or writes it in its own order
    uint64_t lastUpload = 0;  // last frame with an upload in front of it
    std::map<uint64_t, VkBufferView> texel;
};

// Who used a level of a texture last, and how
struct State {
    VkImageLayout layout = VK_IMAGE_LAYOUT_UNDEFINED;
    VkPipelineStageFlags written = 0, read = 0;
    VkAccessFlags access = 0;  // of the last write
    bool operator==(const State &o) const { return layout == o.layout && written == o.written && read == o.read && access == o.access; }
};

struct Tex {
    VkImage i = VK_NULL_HANDLE;
    VmaAllocation a = nullptr;
    VkFormat f = VK_FORMAT_UNDEFINED;
    int w = 1, h = 1, layers = 1, mips = 1, bpp = 4;
    int shape = cv::Slot::FLAT;
    bool depth = false, linear = true, other = false;  // other: the format is not the one that was asked for
    std::atomic<int> refs{1};
    uint64_t lastUse = 0;
    // A clear waits here until something is drawn: it then costs nothing
    bool clearPending = false;
    float cc[4] = {0, 0, 0, 0};
    float cd = 1;
    std::vector<VkImageView> attach;  // one for each level, made when needed
    std::vector<State> state;
};

struct View {
    Tex *tex = nullptr;
    VkImageView v = VK_NULL_HANDLE;
    int base = 0, levels = 1;
    bool none = false;  // a level smaller than one pixel: nothing can be drawn there
};

struct Samp {
    VkSampler s = VK_NULL_HANDLE, nearest = VK_NULL_HANDLE;  // nearest: for formats that cannot be read smoothly
    bool compare = false;
};

struct Bind {
    int name, binding, kind, shape, size;
    bool compare;
    VkShaderStageFlags stages;
    int dynamic;      // which of the offsets that are handed over while drawing, or -1
    int texelFormat;
};

struct Target {
    int mask, blend, bf[4];
};

struct Pipe {
    std::string label, vs, fs;
    int mode = 3, cull = 0, wire = 0, depthTest = 0, compare = 7, depthWrite = 0, logic = 0, wantsDepth = 0;
    std::vector<Target> targets;
    std::vector<int> formats;  // of the attachments it is compiled for in advance; empty: Minecraft's own
    float biasConst = 0, biasSlope = 0;
    std::vector<cv::Attribute> attrs;
    int stride = 0;
    std::map<std::string, int> texelFormats;
    bool compute = false;

    std::vector<Bind> binds;
    std::vector<cv::Input> inputs;
    int dynamics = 0;
    bool vertices = false;  // reads them as plain memory
    VkDescriptorSetLayout setLayout = VK_NULL_HANDLE;
    VkPipelineLayout layout = VK_NULL_HANDLE;
    VkShaderModule modules[2] = {VK_NULL_HANDLE, VK_NULL_HANDLE};
    std::unordered_map<uint64_t, VkPipeline> variants;
    std::mutex lock;
    std::atomic<int> state{0};  // 0 compiling, 1 ready, 2 failed
    // The version used last; only for the drawing thread
    uint64_t lastKey = 0;
    VkPipeline last = VK_NULL_HANDLE;
};

// These are never destroyed: the drawing threads may still use them while the game ends
template <class T> static T &forever() { return *new T; }
static std::mutex &readyLock = forever<std::mutex>();
static std::condition_variable &readyCond = forever<std::condition_variable>();

// ---------------------------------------------------------------- progress of the GPU

static std::atomic<uint64_t> completed{0};
static std::mutex &doneLock = forever<std::mutex>();
static std::condition_variable &doneCond = forever<std::condition_variable>();

struct Flight {
    VkFence fence;
    uint64_t serial;
};
static std::mutex &flightLock = forever<std::mutex>();
static std::condition_variable &flightCond = forever<std::condition_variable>();
static std::deque<Flight> &flights = forever<std::deque<Flight>>();
static std::vector<VkFence> &freeFences = forever<std::vector<VkFence>>();

static void *watchingThread(void *) {
    pthread_setname_np(pthread_self(), "Crystall GPU");
    for (;;) {
        Flight f;
        {
            std::unique_lock<std::mutex> g(flightLock);
            flightCond.wait(g, [] { return !flights.empty(); });
            f = flights.front();
            flights.pop_front();
        }
        if (f.fence) {
            VkResult r = vkWaitForFences(dev, 1, &f.fence, VK_TRUE, UINT64_MAX);
            check(r, "waiting for the graphics chip");
            if (r == VK_SUCCESS) {
                vkResetFences(dev, 1, &f.fence);
                std::lock_guard<std::mutex> g(flightLock);
                freeFences.push_back(f.fence);
            }
        }
        std::lock_guard<std::mutex> g(doneLock);
        if (f.serial > completed.load()) completed.store(f.serial);
        doneCond.notify_all();
    }
    return nullptr;
}

// ---------------------------------------------------------------- names of uniforms and samplers

static std::mutex &nameLock = forever<std::mutex>();
static std::unordered_map<std::string, int> &nameIds = forever<std::unordered_map<std::string, int>>();

static int nameId(const std::string &s) {
    std::lock_guard<std::mutex> g(nameLock);
    auto it = nameIds.find(s);
    if (it != nameIds.end()) return it->second;
    int id = (int)nameIds.size();
    if (id >= MAX_NAMES) {
        LOG("too many shader names, ignoring %s", s.c_str());
        return MAX_NAMES - 1;
    }
    nameIds[s] = id;
    return id;
}

// ---------------------------------------------------------------- buffer memory

static const uint32_t USE_READ = 1, USE_WRITE = 2, USE_UNIFORM = 128;  // GpuBuffer.USAGE_...

static std::mutex &poolLock = forever<std::mutex>();
static std::map<uint64_t, std::vector<Mem *>> &pool = forever<std::map<uint64_t, std::vector<Mem *>>>();
static uint64_t poolBytes = 0;
static const uint64_t POOL_MAX = 64ull << 20;

static uint64_t sizeClass(uint64_t n) {
    if (n <= 256) return 256;
    uint64_t p = 256;
    while (p * 2 <= n) p *= 2;
    uint64_t step = p / 4;
    return (n + step - 1) / step * step;
}

static Mem *takeMemory(uint64_t cap, bool read) {
    {
        std::lock_guard<std::mutex> g(poolLock);
        auto it = pool.find(cap << 1 | read);
        if (it != pool.end() && !it->second.empty()) {
            Mem *m = it->second.back();
            it->second.pop_back();
            poolBytes -= cap;
            return m;
        }
    }
    VkBufferCreateInfo b = {VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
    b.size = cap;
    b.usage = VK_BUFFER_USAGE_VERTEX_BUFFER_BIT | VK_BUFFER_USAGE_INDEX_BUFFER_BIT | VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT | VK_BUFFER_USAGE_STORAGE_BUFFER_BIT |
              VK_BUFFER_USAGE_UNIFORM_TEXEL_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT;
    VmaAllocationCreateInfo a = {};
    a.flags = VMA_ALLOCATION_CREATE_MAPPED_BIT;
    a.requiredFlags = VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT;
    a.preferredFlags = read ? VK_MEMORY_PROPERTY_HOST_CACHED_BIT : VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT;
    Mem *m = new Mem();
    VmaAllocationInfo info = {};
    VkResult r = vmaCreateBuffer(vma, &b, &a, &m->b, &m->a, &info);
    if (r != VK_SUCCESS || !info.pMappedData) {
        check(r, "memory for a buffer");
        delete m;
        return nullptr;
    }
    m->p = (uint8_t *)info.pMappedData;
    m->cap = cap;
    m->read = read;
    return m;
}

// Only the drawing thread gives memory back
static void giveMemory(Mem *m) {
    {
        std::lock_guard<std::mutex> g(poolLock);
        if (m->cap <= (16ull << 20) && poolBytes + m->cap <= POOL_MAX) {
            pool[m->cap << 1 | m->read].push_back(m);
            poolBytes += m->cap;
            return;
        }
    }
    if (m->vertices) vkFreeDescriptorSets(dev, m->verticesPool, 1, &m->vertices);
    vmaDestroyBuffer(vma, m->b, m->a);
    delete m;
}

static Buf *newBuf(uint64_t size, uint32_t usage) {
    // A uniform block may be a little bigger than what Minecraft writes of it
    Mem *m = takeMemory(sizeClass(size + (usage & USE_UNIFORM ? 256 : 0)), usage & USE_READ);
    if (!m) return nullptr;
    Buf *o = new Buf();
    o->m = m;
    o->size = size;
    o->usage = usage;
    return o;
}

// ---------------------------------------------------------------- pipelines

static VkFormatProperties featuresOf(VkFormat f) {
    VkFormatProperties p;
    vkGetPhysicalDeviceFormatProperties(gpu, f, &p);
    return p;
}

// The format a render target gets here
static VkFormat targetFormat(int asked) {
    static std::mutex &lock = forever<std::mutex>();
    static std::map<int, VkFormat> &known = forever<std::map<int, VkFormat>>();
    std::lock_guard<std::mutex> g(lock);
    auto it = known.find(asked);
    if (it != known.end()) return it->second;
    VkFormat f = pixelFormat(asked).format;
    VkFormatFeatureFlags want = VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT |
        (asked == 250 || asked == 252 ? VK_FORMAT_FEATURE_DEPTH_STENCIL_ATTACHMENT_BIT : VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT);
    if ((featuresOf(f).optimalTilingFeatures & want) != want) {
        LOG("this device cannot draw into format %d, it takes %d instead", f, drawable(f));
        f = drawable(f);
    }
    return known[asked] = f;
}

// The formats of a render pass
struct Formats {
    int n = 0;
    VkFormat color[MAX_COLORS] = {}, depth = VK_FORMAT_UNDEFINED;
    uint64_t key = 0;
    void finish() {
        key = depth + 1;
        for (int i = 0; i < n; i++) key = key * 1099511628211ull + color[i] + 1;
        key &= ~(1ull << 63);
    }
};

static std::mutex &passLock = forever<std::mutex>();
static std::map<std::pair<uint64_t, uint32_t>, VkRenderPass> &renderPasses = forever<std::map<std::pair<uint64_t, uint32_t>, VkRenderPass>>();

// load: two bits for each color and then the depth; 0 go on with what is there, 1 clear, 2 whatever
static VkRenderPass renderPass(const Formats &f, uint32_t load) {
    std::lock_guard<std::mutex> g(passLock);
    VkRenderPass &r = renderPasses[{f.key, load}];
    if (r) return r;
    VkAttachmentDescription a[MAX_COLORS + 1] = {};
    VkAttachmentReference c[MAX_COLORS], d = {VK_ATTACHMENT_UNUSED, VK_IMAGE_LAYOUT_UNDEFINED};
    uint32_t n = 0;
    static const VkAttachmentLoadOp OPS[4] = {VK_ATTACHMENT_LOAD_OP_LOAD, VK_ATTACHMENT_LOAD_OP_CLEAR, VK_ATTACHMENT_LOAD_OP_DONT_CARE, VK_ATTACHMENT_LOAD_OP_LOAD};
    auto add = [&](VkFormat format, int op, VkImageLayout layout) {
        a[n].format = format;
        a[n].samples = VK_SAMPLE_COUNT_1_BIT;
        a[n].loadOp = OPS[op & 3];
        a[n].storeOp = VK_ATTACHMENT_STORE_OP_STORE;
        a[n].stencilLoadOp = VK_ATTACHMENT_LOAD_OP_DONT_CARE;
        a[n].stencilStoreOp = VK_ATTACHMENT_STORE_OP_DONT_CARE;
        a[n].initialLayout = a[n].finalLayout = layout;
        return n++;
    };
    for (int i = 0; i < f.n; i++) {
        c[i] = {VK_ATTACHMENT_UNUSED, VK_IMAGE_LAYOUT_UNDEFINED};
        if (f.color[i]) c[i] = {add(f.color[i], load >> i * 2, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL), VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL};
    }
    if (f.depth) d = {add(f.depth, load >> MAX_COLORS * 2, VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL), VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL};
    VkSubpassDescription s = {};
    s.pipelineBindPoint = VK_PIPELINE_BIND_POINT_GRAPHICS;
    s.colorAttachmentCount = f.n;
    s.pColorAttachments = c;
    s.pDepthStencilAttachment = f.depth ? &d : nullptr;
    VkRenderPassCreateInfo i = {VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO};
    i.attachmentCount = n;
    i.pAttachments = a;
    i.subpassCount = 1;
    i.pSubpasses = &s;
    check(vkCreateRenderPass(dev, &i, nullptr, &r), "render pass");
    return r;
}

static VkDescriptorSetLayout verticesLayout;
static std::mutex &layoutLock = forever<std::mutex>();
static std::map<std::vector<uint32_t>, VkDescriptorSetLayout> &setLayouts = forever<std::map<std::vector<uint32_t>, VkDescriptorSetLayout>>();
static std::map<std::pair<VkDescriptorSetLayout, bool>, VkPipelineLayout> &pipelineLayouts = forever<std::map<std::pair<VkDescriptorSetLayout, bool>, VkPipelineLayout>>();

static VkDescriptorType typeOf(const Bind &b) {
    switch (b.kind) {
        case cv::Slot::UNIFORM: return b.dynamic >= 0 ? VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC : VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER;
        case cv::Slot::STORAGE: return VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
        case cv::Slot::TEXEL: return VK_DESCRIPTOR_TYPE_UNIFORM_TEXEL_BUFFER;
        case cv::Slot::IMAGE: return VK_DESCRIPTOR_TYPE_STORAGE_IMAGE;
        default: return VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
    }
}

// Pipelines that read the same kinds of things share their layouts, so they can share what is bound too
static void makeLayouts(Pipe *p, const cv::Program &g) {
    int most = std::min<uint32_t>(16, props.limits.maxDescriptorSetUniformBuffersDynamic);
    std::vector<uint32_t> key;
    std::vector<VkDescriptorSetLayoutBinding> l;
    for (size_t i = 0; i < g.slots.size(); i++) {
        const cv::Slot &s = g.slots[i];
        if (!s.stages) continue;
        if (s.name == "CmVertices") {
            p->vertices = true;
            continue;
        }
        Bind b = {nameId(s.name), (int)i, s.kind, s.shape, std::min(std::max(s.size, 16), (int)std::min<uint32_t>(props.limits.maxUniformBufferRange, 1 << 20)), s.compare, 0, -1, 0};
        b.stages = (s.stages & 1 ? VK_SHADER_STAGE_VERTEX_BIT : 0) | (s.stages & 2 ? VK_SHADER_STAGE_FRAGMENT_BIT : 0) | (s.stages & 4 ? VK_SHADER_STAGE_COMPUTE_BIT : 0);
        if (s.kind == cv::Slot::UNIFORM && p->dynamics < most) b.dynamic = p->dynamics++;
        auto it = p->texelFormats.find(s.name);
        b.texelFormat = it != p->texelFormats.end() ? it->second : 0;
        p->binds.push_back(b);
        l.push_back({(uint32_t)i, typeOf(b), 1, b.stages, nullptr});
        key.insert(key.end(), {(uint32_t)i, (uint32_t)typeOf(b), b.stages});
    }
    std::lock_guard<std::mutex> lk(layoutLock);
    VkDescriptorSetLayout &s = setLayouts[key];
    if (!s) {
        VkDescriptorSetLayoutCreateInfo i = {VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO};
        i.bindingCount = (uint32_t)l.size();
        i.pBindings = l.data();
        check(vkCreateDescriptorSetLayout(dev, &i, nullptr, &s), "layout of a set");
    }
    p->setLayout = s;
    VkPipelineLayout &o = pipelineLayouts[{s, p->vertices}];
    if (!o) {
        VkDescriptorSetLayout both[2] = {s, verticesLayout};
        VkPipelineLayoutCreateInfo i = {VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};
        i.setLayoutCount = p->vertices ? 2 : 1;
        i.pSetLayouts = both;
        check(vkCreatePipelineLayout(dev, &i, nullptr, &o), "layout of a pipeline");
    }
    p->layout = o;
}

static std::atomic<int> newPipelines{0};

// depthOn: this pass has a depth picture that belongs to it
// Whole numbers that the shader takes as normal ones
static VkFormat asRead(VkFormat f, int type) {
    VkFormat to = f;
    if (type == 0) {
        switch (f) {
            case VK_FORMAT_R8G8_UINT: to = VK_FORMAT_R8G8_USCALED; break;
            case VK_FORMAT_R8G8B8A8_UINT: to = VK_FORMAT_R8G8B8A8_USCALED; break;
            case VK_FORMAT_R8G8_SINT: to = VK_FORMAT_R8G8_SSCALED; break;
            case VK_FORMAT_R8G8B8A8_SINT: to = VK_FORMAT_R8G8B8A8_SSCALED; break;
            case VK_FORMAT_R16G16_UINT: to = VK_FORMAT_R16G16_USCALED; break;
            case VK_FORMAT_R16G16B16A16_UINT: to = VK_FORMAT_R16G16B16A16_USCALED; break;
            case VK_FORMAT_R16G16_SINT: to = VK_FORMAT_R16G16_SSCALED; break;
            case VK_FORMAT_R16G16B16A16_SINT: to = VK_FORMAT_R16G16B16A16_SSCALED; break;
            default: break;
        }
    }
    return to == f || (featuresOf(to).bufferFeatures & VK_FORMAT_FEATURE_VERTEX_BUFFER_BIT) ? to : f;
}

static VkPipeline variant(Pipe *p, const Formats &f, bool depthOn) {
    uint64_t key = f.key | (uint64_t)depthOn << 63;
    std::lock_guard<std::mutex> g(p->lock);
    auto it = p->variants.find(key);
    if (it != p->variants.end()) return it->second;

    VkPipelineShaderStageCreateInfo stages[2] = {};
    for (int i = 0; i < 2; i++) {
        stages[i].sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
        stages[i].stage = i ? VK_SHADER_STAGE_FRAGMENT_BIT : VK_SHADER_STAGE_VERTEX_BIT;
        stages[i].module = p->modules[i];
        stages[i].pName = "main";
    }
    // Buffer 0: the vertices; 1: zeros for attributes the vertex format does not have
    VkVertexInputBindingDescription vb[2] = {{0, (uint32_t)p->stride, VK_VERTEX_INPUT_RATE_VERTEX}, {1, 0, VK_VERTEX_INPUT_RATE_VERTEX}};
    std::vector<VkVertexInputAttributeDescription> va;
    for (auto &in : p->inputs) {
        if (in.attribute >= 0) va.push_back({(uint32_t)in.location, 0, asRead(vertexFormat(p->attrs[in.attribute].format), in.type), (uint32_t)p->attrs[in.attribute].offset});
        else va.push_back({(uint32_t)in.location, 1, in.type == 1 ? VK_FORMAT_R32G32B32A32_SINT : in.type == 2 ? VK_FORMAT_R32G32B32A32_UINT : VK_FORMAT_R32G32B32A32_SFLOAT, 0});
    }
    VkPipelineVertexInputStateCreateInfo v = {VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO};
    v.vertexBindingDescriptionCount = 2;
    v.pVertexBindingDescriptions = vb;
    v.vertexAttributeDescriptionCount = (uint32_t)va.size();
    v.pVertexAttributeDescriptions = va.data();
    VkPipelineInputAssemblyStateCreateInfo ia = {VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO};
    ia.topology = p->mode == MODE_FAN ? VK_PRIMITIVE_TOPOLOGY_TRIANGLE_FAN : (VkPrimitiveTopology)p->mode;
    VkPipelineViewportStateCreateInfo vp = {VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO};
    vp.viewportCount = vp.scissorCount = 1;
    VkPipelineRasterizationStateCreateInfo rs = {VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO};
    rs.polygonMode = p->wire && has.fillModeNonSolid ? VK_POLYGON_MODE_LINE : VK_POLYGON_MODE_FILL;
    rs.cullMode = p->cull ? VK_CULL_MODE_BACK_BIT : VK_CULL_MODE_NONE;
    rs.frontFace = VK_FRONT_FACE_CLOCKWISE;  // y runs the other way, so the direction does too
    rs.depthBiasEnable = p->biasConst != 0 || p->biasSlope != 0;
    rs.depthBiasConstantFactor = p->biasConst;
    rs.depthBiasSlopeFactor = p->biasSlope;
    rs.lineWidth = 1;
    VkPipelineMultisampleStateCreateInfo ms = {VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO};
    ms.rasterizationSamples = VK_SAMPLE_COUNT_1_BIT;
    VkPipelineDepthStencilStateCreateInfo ds = {VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO};
    ds.depthTestEnable = p->depthTest && depthOn;
    ds.depthWriteEnable = ds.depthTestEnable && p->depthWrite;
    ds.depthCompareOp = (VkCompareOp)p->compare;
    VkPipelineColorBlendAttachmentState ba[MAX_COLORS] = {};
    for (int i = 0; i < f.n; i++) {
        // What the shader does not write stays as it is
        if (i >= (int)p->targets.size() || !f.color[i]) continue;
        const Target &t = p->targets[i];
        ba[i].colorWriteMask = writeMask(t.mask);
        if (t.blend && t.mask && !p->logic) {
            ba[i].blendEnable = VK_TRUE;
            ba[i].srcColorBlendFactor = blendFactor(t.bf[0]);
            ba[i].dstColorBlendFactor = blendFactor(t.bf[1]);
            ba[i].srcAlphaBlendFactor = blendFactor(t.bf[2]);
            ba[i].dstAlphaBlendFactor = blendFactor(t.bf[3]);
        }
        if (p->logic && !has.logicOp) {
            // Selected text without the operation that turns its color around: the text shines through
            ba[i].blendEnable = VK_TRUE;
            ba[i].srcColorBlendFactor = ba[i].srcAlphaBlendFactor = VK_BLEND_FACTOR_CONSTANT_ALPHA;
            ba[i].dstColorBlendFactor = ba[i].dstAlphaBlendFactor = VK_BLEND_FACTOR_ONE_MINUS_CONSTANT_ALPHA;
        }
    }
    if (!has.independentBlend) {
        for (int i = 1; i < f.n; i++) ba[i] = ba[0];
    }
    VkPipelineColorBlendStateCreateInfo cb = {VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO};
    cb.logicOpEnable = p->logic && has.logicOp;
    cb.logicOp = VK_LOGIC_OP_OR_REVERSE;
    cb.attachmentCount = f.n;
    cb.pAttachments = ba;
    cb.blendConstants[3] = 0.6f;
    VkDynamicState dynamic[2] = {VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR};
    VkPipelineDynamicStateCreateInfo dy = {VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO};
    dy.dynamicStateCount = 2;
    dy.pDynamicStates = dynamic;
    VkGraphicsPipelineCreateInfo i = {VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO};
    i.stageCount = 2;
    i.pStages = stages;
    i.pVertexInputState = &v;
    i.pInputAssemblyState = &ia;
    i.pViewportState = &vp;
    i.pRasterizationState = &rs;
    i.pMultisampleState = &ms;
    i.pDepthStencilState = &ds;
    i.pColorBlendState = &cb;
    i.pDynamicState = &dy;
    i.layout = p->layout;
    i.renderPass = renderPass(f, 0);
    VkPipeline s = VK_NULL_HANDLE;
    VkResult r = vkCreateGraphicsPipelines(dev, pipelineCache, 1, &i, nullptr, &s);
    if (r != VK_SUCCESS) {
        LOG("pipeline %s: error %d", p->label.c_str(), r);
        s = VK_NULL_HANDLE;
    }
    p->variants[key] = s;
    newPipelines++;
    return s;
}

// ---- shaders are kept on disk: translating them takes much longer than reading them

static const int CACHE_VERSION = 2;  // to be raised when shaders.cpp changes what it writes
static std::string cacheFolder;

struct Packer {
    std::string s;
    void i(int64_t v) { s.append((const char *)&v, 8); }
    void t(const std::string &v) {
        i((int64_t)v.size());
        s += v;
    }
};

struct Unpacker {
    const char *p, *end;
    bool ok = true;
    int64_t i() {
        int64_t v = 0;
        if (end - p < 8) return ok = false, 0;
        memcpy(&v, p, 8);
        p += 8;
        return v;
    }
    int64_t count() {
        int64_t n = i();
        if (n < 0 || n > end - p) return ok = false, 0;
        return n;
    }
    std::string t() {
        int64_t n = count();
        std::string v(p, (size_t)n);
        p += n;
        return v;
    }
};

// Two sums of different kinds: 128 bits are enough to tell shaders apart and to notice a damaged file
static std::string sum(const std::string &s) {
    uint64_t a = 14695981039346656037ull, b = 0x9e3779b97f4a7c15ull;
    for (unsigned char c : s) {
        a = (a ^ c) * 1099511628211ull;
        b = (b + c) * 0xbf58476d1ce4e5b9ull;
        b ^= b >> 29;
    }
    char t[33];
    snprintf(t, sizeof t, "%016llx%016llx", (unsigned long long)a, (unsigned long long)b);
    return t;
}

static std::string readFile(const std::string &path) {
    std::string s;
    FILE *f = fopen(path.c_str(), "rb");
    if (!f) return s;
    char part[65536];
    for (size_t n; (n = fread(part, 1, sizeof part, f)) > 0;) s.append(part, n);
    fclose(f);
    return s;
}

static void writeFile(const std::string &path, const std::string &s) {
    static std::atomic<int> number{0};
    std::string part = path + "." + std::to_string(number++);
    FILE *f = fopen(part.c_str(), "wb");
    if (!f) return;
    bool ok = fwrite(s.data(), 1, s.size(), f) == s.size();
    ok = !fclose(f) && ok;
    if (!ok || rename(part.c_str(), path.c_str())) remove(part.c_str());
}

static std::string cacheKey(Pipe *p) {
    if (cacheFolder.empty()) return "";
    Packer k;
    k.i(CACHE_VERSION);
    k.t(p->vs);
    k.t(p->fs);
    for (auto &a : p->attrs) k.t(a.name);
    k.i(p->mode == 0);
    k.i(p->compute);
    return cacheFolder + "/" + sum(k.s);
}

static bool readCache(const std::string &key, cv::Program &out) {
    if (key.empty()) return false;
    std::string d = readFile(key);
    if (d.size() < 40 || sum(d.substr(32)) != d.substr(0, 32)) return false;
    Unpacker u = {d.data() + 32, d.data() + d.size()};
    cv::Program g;
    for (auto &c : g.code) {
        std::string t = u.t();
        c.resize(t.size() / 4);
        memcpy(c.data(), t.data(), c.size() * 4);
    }
    for (int64_t k = u.count(); k > 0 && u.ok; k--) {
        cv::Slot s;
        s.name = u.t();
        s.kind = (int)u.i();
        s.shape = (int)u.i();
        s.stages = (int)u.i();
        s.size = (int)u.i();
        s.compare = u.i();
        g.slots.push_back(s);
    }
    for (int64_t k = u.count(); k > 0 && u.ok; k--) {
        cv::Input in;
        in.location = (int)u.i();
        in.attribute = (int)u.i();
        in.type = (int)u.i();
        g.inputs.push_back(in);
    }
    if (!u.ok) return false;
    out = std::move(g);
    return true;
}

static void writeCache(const std::string &key, const cv::Program &g) {
    if (key.empty()) return;
    Packer w;
    for (auto &c : g.code) w.t(std::string((const char *)c.data(), c.size() * 4));
    w.i((int64_t)g.slots.size());
    for (auto &s : g.slots) w.t(s.name), w.i(s.kind), w.i(s.shape), w.i(s.stages), w.i(s.size), w.i(s.compare);
    w.i((int64_t)g.inputs.size());
    for (auto &in : g.inputs) w.i(in.location), w.i(in.attribute), w.i(in.type);
    writeFile(key, sum(w.s) + w.s);
}

static VkShaderModule module(const std::vector<uint32_t> &code) {
    VkShaderModuleCreateInfo i = {VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO};
    i.codeSize = code.size() * 4;
    i.pCode = code.data();
    VkShaderModule m = VK_NULL_HANDLE;
    check(vkCreateShaderModule(dev, &i, nullptr, &m), "shader");
    return m;
}

static void compilePipe(Pipe *p) {
    bool ok = false;
    cv::Program g;
    std::string error, key = cacheKey(p);
    bool known = readCache(key, g);
    if (!known && !(p->compute ? cv::translateCompute(p->vs, g, error) : cv::translate(p->vs, p->fs, p->attrs, p->mode == 0, g, error))) {
        LOG("%s: %s", p->label.c_str(), error.c_str());
    } else {
        if (!known) writeCache(key, g);
        // Not needed any more, and with a shader pack it is a lot of text
        std::string().swap(p->vs);
        std::string().swap(p->fs);
        makeLayouts(p, g);
        p->inputs = g.inputs;
        p->modules[0] = module(g.code[0]);
        if (p->compute) {
            VkComputePipelineCreateInfo i = {VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO};
            i.stage = {VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, nullptr, 0, VK_SHADER_STAGE_COMPUTE_BIT, p->modules[0], "main", nullptr};
            i.layout = p->layout;
            VkResult r = p->modules[0] ? vkCreateComputePipelines(dev, pipelineCache, 1, &i, nullptr, &p->last) : VK_ERROR_UNKNOWN;
            if (r != VK_SUCCESS) LOG("compute pipeline %s: error %d", p->label.c_str(), r);
            else p->variants[0] = p->last;
            ok = r == VK_SUCCESS;
        } else {
            p->modules[1] = module(g.code[1]);
            Formats f;
            f.n = p->formats.empty() ? 1 : std::min(MAX_COLORS, (int)p->formats.size());
            for (int i = 0; i < f.n; i++) f.color[i] = p->formats.empty() ? VK_FORMAT_R8G8B8A8_UNORM : p->formats[i] ? targetFormat(p->formats[i]) : VK_FORMAT_UNDEFINED;
            if (p->wantsDepth) f.depth = targetFormat(252);
            f.finish();
            ok = p->modules[0] && p->modules[1] && variant(p, f, p->wantsDepth);
        }
    }
    std::lock_guard<std::mutex> l(readyLock);
    p->state = ok ? 1 : 2;
    readyCond.notify_all();
}

static bool waitReady(Pipe *p) {
    int s = p->state.load(std::memory_order_acquire);
    if (s) return s == 1;
    std::unique_lock<std::mutex> g(readyLock);
    readyCond.wait(g, [&] { return p->state.load() != 0; });
    return p->state.load() == 1;
}

// ---- work for other threads

static std::mutex &jobLock = forever<std::mutex>();
static std::condition_variable &jobCond = forever<std::condition_variable>();
static std::deque<std::function<void()>> &jobs = forever<std::deque<std::function<void()>>>();

static void later(std::function<void()> f) {
    {
        std::lock_guard<std::mutex> g(jobLock);
        jobs.push_back(std::move(f));
    }
    jobCond.notify_one();
}

static void *workingThread(void *) {
    pthread_setname_np(pthread_self(), "Crystall shader");
    for (;;) {
        std::function<void()> f;
        {
            std::unique_lock<std::mutex> g(jobLock);
            jobCond.wait(g, [] { return !jobs.empty(); });
            f = std::move(jobs.front());
            jobs.pop_front();
        }
        f();
    }
    return nullptr;
}

static void startThread(void *(*f)(void *)) {
    pthread_attr_t a;
    pthread_attr_init(&a);
    pthread_attr_setstacksize(&a, 8 << 20);  // the shader compiler goes deep
    pthread_attr_setdetachstate(&a, PTHREAD_CREATE_DETACHED);
    pthread_t t;
    pthread_create(&t, &a, f, nullptr);
    pthread_attr_destroy(&a);
}

static void savePipelines() {
    if (cacheFolder.empty()) return;
    size_t n = 0;
    if (vkGetPipelineCacheData(dev, pipelineCache, &n, nullptr) != VK_SUCCESS || !n) return;
    std::string s(n, 0);
    if (vkGetPipelineCacheData(dev, pipelineCache, &n, &s[0]) != VK_SUCCESS) return;
    s.resize(n);
    writeFile(cacheFolder + "/pipelines", sum(s) + s);
}

#include "draw.h"
#include "java.h"
