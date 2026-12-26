// The start and everything Minecraft calls. Part of engine.cpp.
#pragma once

struct Block {
    uint8_t *p;
    size_t len;
};
static const size_t BLOCK_SIZE = 256 << 10;
static std::mutex &subLock = forever<std::mutex>();
static std::condition_variable &subCond = forever<std::condition_variable>();
static std::deque<Block> &subs = forever<std::deque<Block>>();
static std::vector<uint8_t *> &freeBlocks = forever<std::vector<uint8_t *>>();

static void *drawingThread(void *) {
    pthread_setname_np(pthread_self(), "Crystall Vulkan");
    for (;;) {
        Block b;
        {
            std::unique_lock<std::mutex> g(subLock);
            subCond.wait(g, [] { return !subs.empty(); });
            b = subs.front();
            subs.pop_front();
        }
        run(b.p, b.len);
        std::lock_guard<std::mutex> g(subLock);
        freeBlocks.push_back(b.p);
    }
    return nullptr;
}

static uint8_t *takeBlock() {
    std::lock_guard<std::mutex> g(subLock);
    if (freeBlocks.empty()) return (uint8_t *)malloc(BLOCK_SIZE);
    uint8_t *p = freeBlocks.back();
    freeBlocks.pop_back();
    return p;
}

// ---------------------------------------------------------------- objects

static Tex *newTex(int format, int w, int h, int layers, int mips, int usage) {
    // Bits Minecraft does not use: 32 a volume with "layers" as its depth, 64 compute shaders write into it
    bool cube = usage & 16, volume = usage & 32, target = usage & 8;
    Pixel px = pixelFormat(format);
    Tex *o = new Tex();
    o->depth = format == 250 || format == 252;
    o->f = target || o->depth ? targetFormat(format) : px.format;
    o->other = o->f != px.format;
    o->shape = cube ? cv::Slot::CUBE : volume ? cv::Slot::VOLUME : cv::Slot::FLAT;
    // OpenGL takes more levels than the size allows (16x16 with 6), Vulkan does not. The extra ones have no pixels.
    int most = 1;
    while (std::max(w, h) >> most) most++;
    o->w = w, o->h = h, o->layers = layers, o->mips = std::min(mips, most), o->bpp = px.bytes;
    VkFormatFeatureFlags can = featuresOf(o->f).optimalTilingFeatures;
    o->linear = can & VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT;
    VkImageCreateInfo i = {VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO};
    i.flags = cube ? VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT : 0;
    i.imageType = volume ? VK_IMAGE_TYPE_3D : VK_IMAGE_TYPE_2D;
    i.format = o->f;
    i.extent = {(uint32_t)w, (uint32_t)h, volume ? (uint32_t)layers : 1u};
    i.mipLevels = o->mips;
    i.arrayLayers = cube ? 6 : 1;
    i.samples = VK_SAMPLE_COUNT_1_BIT;
    i.tiling = VK_IMAGE_TILING_OPTIMAL;
    i.usage = VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT;
    if (o->depth) i.usage |= VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT;
    else if (target) i.usage |= VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
    if ((usage & 64) && (can & VK_FORMAT_FEATURE_STORAGE_IMAGE_BIT)) i.usage |= VK_IMAGE_USAGE_STORAGE_BIT;
    VmaAllocationCreateInfo a = {};
    a.preferredFlags = VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT;
    // The big ones a shader pack draws into get memory of their own: they come and go with the size of the window
    if (target && w * h > 1 << 20) a.flags = VMA_ALLOCATION_CREATE_DEDICATED_MEMORY_BIT;
    VkResult r = vmaCreateImage(vma, &i, &a, &o->i, &o->a, nullptr);
    if (r != VK_SUCCESS) {
        LOG("texture %dx%d, format %d: error %d", w, h, o->f, r);
        delete o;
        return nullptr;
    }
    o->state.resize(o->mips);
    // New memory can hold anything: start with nothing in it, as drivers do for OpenGL
    o->clearPending = target;
    return o;
}

static View *viewOf(Tex *t, int base, int levels) {
    View *v = new View();
    v->tex = t;
    v->none = base >= t->mips;
    v->base = std::min(base, t->mips - 1);
    v->levels = std::min(levels, t->mips - v->base);
    v->v = makeView(t, v->base, v->levels, false);
    t->refs++;
    return v;
}

static Samp *newSamp(bool clampU, bool clampV, bool linearMin, bool linearMag, int aniso, float maxLod, bool compare) {
    VkSamplerCreateInfo i = {VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO};
    i.addressModeU = i.addressModeW = clampU ? VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE : VK_SAMPLER_ADDRESS_MODE_REPEAT;
    i.addressModeV = clampV ? VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE : VK_SAMPLER_ADDRESS_MODE_REPEAT;
    i.maxLod = maxLod >= 0 ? maxLod : VK_LOD_CLAMP_NONE;
    i.compareEnable = compare;
    i.compareOp = compare ? VK_COMPARE_OP_LESS_OR_EQUAL : VK_COMPARE_OP_ALWAYS;
    Samp *s = new Samp();
    s->compare = compare;
    check(vkCreateSampler(dev, &i, nullptr, &s->nearest), "sampler");
    i.minFilter = linearMin ? VK_FILTER_LINEAR : VK_FILTER_NEAREST;
    i.magFilter = linearMag ? VK_FILTER_LINEAR : VK_FILTER_NEAREST;
    i.mipmapMode = VK_SAMPLER_MIPMAP_MODE_LINEAR;
    i.maxAnisotropy = std::min((float)aniso, props.limits.maxSamplerAnisotropy);
    i.anisotropyEnable = has.samplerAnisotropy && i.maxAnisotropy > 1;
    check(vkCreateSampler(dev, &i, nullptr, &s->s), "sampler");
    return s;
}

// ---------------------------------------------------------------- start

static void openCache() {
    const char *base = getenv("CRYSTALL_VULKAN_CACHE");
    if (!base) base = getenv("TMPDIR");
    if (!base || !*base) return;
    std::string f = std::string(base) + "/crystall-vulkan";
    mkdir(f.c_str(), 0700);
    if (!access(f.c_str(), W_OK)) cacheFolder = f;
}

static void prepareDummies() {
    zeroes = takeMemory(65536, false);
    memset(zeroes->p, 0, 65536);
    struct {
        View *v;
        int format, layers, usage;
    } all[] = {{&dummyFlat, 70, 1, 0}, {&dummyCube, 70, 6, 16}, {&dummyVolume, 70, 1, 32}, {&dummyDepth, 252, 1, 0}};
    VkCommandBuffer c = mainCommands();
    for (auto &x : all) {
        Tex *t = newTex(x.format, 1, 1, x.layers, 1, x.usage);
        x.v->tex = t;
        x.v->v = makeView(t, 0, 1, false);
        VkImageSubresourceRange r = {aspect(t), 0, 1, 0, VK_REMAINING_ARRAY_LAYERS};
        use(c, t, 0, 1, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_ACCESS_TRANSFER_WRITE_BIT);
        VkClearColorValue white = {{1, 1, 1, 1}};
        VkClearDepthStencilValue far = {1, 0};
        if (t->depth) vkCmdClearDepthStencilImage(c, t->i, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, &far, 1, &r);
        else vkCmdClearColorImage(c, t->i, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, &white, 1, &r);
        use(c, t, 0, 1, READ, SHADERS | VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT, VK_ACCESS_SHADER_READ_BIT);
    }
    dummySampler = *newSamp(true, true, true, true, 1, 0, false);
    dummyCompare = *newSamp(true, true, true, true, 1, 0, true);
}

static const char *PRESENT_VERTEX = R"(#version 330
out vec2 uv;
void main() {
    vec2 q = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
    uv = vec2(q.x, 1.0 - q.y);
    gl_Position = vec4(q * 2.0 - 1.0, 0.0, 1.0);
}
)";
static const char *PRESENT_FRAGMENT = R"(#version 330
in vec2 uv;
uniform sampler2D CmPicture;
out vec4 color;
void main() { color = vec4(texture(CmPicture, uv).rgb, 1.0); }
)";

static bool start() {
#ifdef __ANDROID__
    // Crystall may have loaded another driver than the one of the system (Turnip on Qualcomm's chips)
    void *app = dlopen("libpojavexec.so", RTLD_NOW);
    auto handle = app ? (void *(*)())dlsym(app, "maybe_load_vulkan") : nullptr;
    frameShown = app ? (void (*)())dlsym(app, "crystallFrameShown") : nullptr;
    void ***environment = app ? (void ***)dlsym(app, "pojav_environ") : nullptr;
    if (environment && *environment) windowPlace = *environment;  // its first entry
    void *lib = handle ? handle() : dlopen("libvulkan.so", RTLD_NOW);
#else
    void *lib = dlopen("libvulkan.so.1", RTLD_NOW);
#endif
    if (lib) vkGetInstanceProcAddr = (PFN_vkGetInstanceProcAddr)dlsym(lib, "vkGetInstanceProcAddr");
    if (!vkGetInstanceProcAddr) {
        LOG("this device has no Vulkan");
        return false;
    }
#define LOAD(f) f = (PFN_##f)vkGetInstanceProcAddr(nullptr, #f);
    GLOBAL_FUNCTIONS(LOAD)
#undef LOAD
    VkApplicationInfo app1 = {VK_STRUCTURE_TYPE_APPLICATION_INFO, nullptr, "Crystall", 1, "Crystall Vulkan", 1, VK_API_VERSION_1_1};
    VkInstanceCreateInfo ii = {VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO};
    ii.pApplicationInfo = &app1;
#ifdef __ANDROID__
    const char *extensions[] = {VK_KHR_SURFACE_EXTENSION_NAME, VK_KHR_ANDROID_SURFACE_EXTENSION_NAME};
#else
    // The test: a window that only exists in memory
    const char *extensions[] = {VK_KHR_SURFACE_EXTENSION_NAME, VK_EXT_HEADLESS_SURFACE_EXTENSION_NAME};
#endif
    uint32_t n = 0;
    vkEnumerateInstanceExtensionProperties(nullptr, &n, nullptr);
    std::vector<VkExtensionProperties> offered(n);
    vkEnumerateInstanceExtensionProperties(nullptr, &n, offered.data());
    for (auto &e : offered) ii.enabledExtensionCount += !strcmp(e.extensionName, extensions[0]) || !strcmp(e.extensionName, extensions[1]);
    ii.ppEnabledExtensionNames = extensions;
    if (ii.enabledExtensionCount != 2) ii.enabledExtensionCount = 0;  // without a window, for tests
    VkResult r = vkCreateInstance(&ii, nullptr, &instance);
    if (r != VK_SUCCESS) {
        LOG("Vulkan did not start: error %d", r);
        return false;
    }
#define LOAD(f) f = (PFN_##f)vkGetInstanceProcAddr(instance, #f);
    INSTANCE_FUNCTIONS(LOAD)
#undef LOAD
    vkEnumeratePhysicalDevices(instance, &n, nullptr);
    std::vector<VkPhysicalDevice> all(n);
    vkEnumeratePhysicalDevices(instance, &n, all.data());
    if (all.empty()) return false;
    gpu = all[0];
    vkGetPhysicalDeviceProperties(gpu, &props);
    if (props.apiVersion < VK_API_VERSION_1_1) {
        LOG("%s only has Vulkan 1.0", props.deviceName);
        return false;
    }
    vkGetPhysicalDeviceQueueFamilyProperties(gpu, &n, nullptr);
    std::vector<VkQueueFamilyProperties> families(n);
    vkGetPhysicalDeviceQueueFamilyProperties(gpu, &n, families.data());
    family = n;
    for (uint32_t i = 0; i < n && family == n; i++) {
        if ((families[i].queueFlags & (VK_QUEUE_GRAPHICS_BIT | VK_QUEUE_COMPUTE_BIT)) == (VK_QUEUE_GRAPHICS_BIT | VK_QUEUE_COMPUTE_BIT)) family = i;
    }
    if (family == n) return false;

    VkPhysicalDeviceFeatures can;
    vkGetPhysicalDeviceFeatures(gpu, &can);
#define WANT(f) has.f = can.f;
    WANT(fillModeNonSolid) WANT(logicOp) WANT(samplerAnisotropy) WANT(independentBlend) WANT(shaderClipDistance) WANT(shaderImageGatherExtended)
    WANT(shaderStorageImageExtendedFormats) WANT(shaderStorageImageWriteWithoutFormat) WANT(shaderStorageImageReadWithoutFormat)
    WANT(fragmentStoresAndAtomics) WANT(vertexPipelineStoresAndAtomics) WANT(fullDrawIndexUint32) WANT(imageCubeArray) WANT(shaderInt16)
    WANT(shaderUniformBufferArrayDynamicIndexing) WANT(shaderSampledImageArrayDynamicIndexing)
#undef WANT
    vkEnumerateDeviceExtensionProperties(gpu, nullptr, &n, nullptr);
    std::vector<VkExtensionProperties> known(n);
    vkEnumerateDeviceExtensionProperties(gpu, nullptr, &n, known.data());
    std::vector<const char *> wanted;
    for (auto &e : known) {
        if (ii.enabledExtensionCount && !strcmp(e.extensionName, VK_KHR_SWAPCHAIN_EXTENSION_NAME)) wanted.push_back(VK_KHR_SWAPCHAIN_EXTENSION_NAME);
    }
    float priority = 1;
    VkDeviceQueueCreateInfo q = {VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO};
    q.queueFamilyIndex = family;
    q.queueCount = 1;
    q.pQueuePriorities = &priority;
    VkDeviceCreateInfo di = {VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO};
    di.queueCreateInfoCount = 1;
    di.pQueueCreateInfos = &q;
    di.pEnabledFeatures = &has;
    di.enabledExtensionCount = (uint32_t)wanted.size();
    di.ppEnabledExtensionNames = wanted.data();
    r = vkCreateDevice(gpu, &di, nullptr, &dev);
    if (r != VK_SUCCESS) {
        LOG("%s did not start: error %d", props.deviceName, r);
        return false;
    }
#define LOAD(f) f = (PFN_##f)vkGetDeviceProcAddr(dev, #f);
    DEVICE_FUNCTIONS(LOAD)
#undef LOAD
    vkGetDeviceQueue(dev, family, 0, &queue);
    LOG("%s, Vulkan %d.%d.%d, driver %x", props.deviceName, VK_API_VERSION_MAJOR(props.apiVersion), VK_API_VERSION_MINOR(props.apiVersion),
        VK_API_VERSION_PATCH(props.apiVersion), props.driverVersion);

    VmaVulkanFunctions vf = {};
    vf.vkGetInstanceProcAddr = vkGetInstanceProcAddr;
    vf.vkGetDeviceProcAddr = vkGetDeviceProcAddr;
    VmaAllocatorCreateInfo ai = {};
    ai.physicalDevice = gpu;
    ai.device = dev;
    ai.instance = instance;
    ai.pVulkanFunctions = &vf;
    ai.vulkanApiVersion = VK_API_VERSION_1_1;
    ai.preferredLargeHeapBlockSize = 64ull << 20;
    r = vmaCreateAllocator(&ai, &vma);
    if (r != VK_SUCCESS) {
        check(r, "memory");
        return false;
    }
    VkCommandPoolCreateInfo cp = {VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
    cp.flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
    cp.queueFamilyIndex = family;
    check(vkCreateCommandPool(dev, &cp, nullptr, &commandPool), "commands");
    for (VkSemaphore &s : arrived) {
        VkSemaphoreCreateInfo i = {VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
        vkCreateSemaphore(dev, &i, nullptr, &s);
    }
    openCache();
    VkPipelineCacheCreateInfo pc = {VK_STRUCTURE_TYPE_PIPELINE_CACHE_CREATE_INFO};
    std::string kept = cacheFolder.empty() ? "" : readFile(cacheFolder + "/pipelines");
    if (kept.size() > 32 && sum(kept.substr(32)) == kept.substr(0, 32)) {
        pc.initialDataSize = kept.size() - 32;
        pc.pInitialData = kept.data() + 32;
    }
    check(vkCreatePipelineCache(dev, &pc, nullptr, &pipelineCache), "kept pipelines");
    VkDescriptorSetLayoutBinding vb = {0, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 1, VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT, nullptr};
    VkDescriptorSetLayoutCreateInfo vl = {VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO};
    vl.bindingCount = 1;
    vl.pBindings = &vb;
    check(vkCreateDescriptorSetLayout(dev, &vl, nullptr, &verticesLayout), "layout of a set");
    prepareDummies();
    pictureName = nameId("CmPicture");
    int cores = (int)sysconf(_SC_NPROCESSORS_ONLN);
    for (int i = 0; i < std::max(2, cores - 2); i++) startThread(workingThread);
    presentPipe = new Pipe();
    presentPipe->label = "present";
    presentPipe->vs = PRESENT_VERTEX;
    presentPipe->fs = PRESENT_FRAGMENT;
    presentPipe->targets.push_back({15, 0, {1, 0, 1, 0}});
    later([] { compilePipe(presentPipe); });
    startThread(watchingThread);
    startThread(drawingThread);
    return true;
}

// ---------------------------------------------------------------- Java

static std::string str(JNIEnv *env, jstring s) {
    if (!s) return "";
    const char *c = env->GetStringUTFChars(s, nullptr);
    std::string r = c;
    env->ReleaseStringUTFChars(s, c);
    return r;
}

JFN(jstring, init)(JNIEnv *env, jclass, jlong w) {
    (void)w;
    static bool ok = start();
    if (!ok) return nullptr;
#ifdef __ANDROID__
    if (w && !window) window = (void *)w;
    if (windowPlace && *windowPlace) window = *windowPlace;
    chainOld = true;
#else
    if (vkCreateSwapchainKHR) window = &window;
#endif
    return env->NewStringUTF(props.deviceName);
}

// 0: how big a texture can be, 1: where in a buffer uniforms may start, 2: whether init wants the window as it is, 3: Vulkan
JFN(jint, limit)(JNIEnv *, jclass, jint what) {
    if (what == 0) return (jint)std::min(16384u, props.limits.maxImageDimension2D);
    if (what == 1) return (jint)std::max<uint64_t>({16, props.limits.minUniformBufferOffsetAlignment, props.limits.minTexelBufferOffsetAlignment});
    return 1;
}

JFN(jint, name)(JNIEnv *env, jclass, jstring s) { return nameId(str(env, s)); }

JFN(jlong, newBuffer)(JNIEnv *, jclass, jlong size, jint usage) { return (jlong)newBuf(size, usage); }

JFN(jlong, contents)(JNIEnv *, jclass, jlong b) { return (jlong)((Buf *)b)->m->p; }

JFN(jlong, newTexture)(JNIEnv *, jclass, jint format, jint w, jint h, jint layers, jint mips, jint usage, jstring) {
    return (jlong)newTex(format, w, h, layers, mips, usage);
}

JFN(jlong, newView)(JNIEnv *, jclass, jlong tex, jint base, jint levels) { return (jlong)viewOf((Tex *)tex, base, levels); }

JFN(jlong, newSampler)(JNIEnv *, jclass, jboolean clampU, jboolean clampV, jboolean linearMin, jboolean linearMag, jint aniso, jfloat maxLod, jboolean compare) {
    return (jlong)newSamp(clampU, clampV, linearMin, linearMag, aniso, maxLod, compare);
}

// state: mode, cull, wireframe, depth test, compare, depth write, logic op, wants depth, stride
// targets: for every color attachment its write mask, whether it blends, srcRGB, dstRGB, srcA, dstA
// formats: of the attachments, or empty for Minecraft's single RGBA8
JFN(jlong, newPipeline)(JNIEnv *env, jclass, jstring label, jstring vs, jstring fs, jintArray state, jfloat biasConst, jfloat biasSlope,
                        jobjectArray attrNames, jintArray attrInfo, jobjectArray texelNames, jintArray texelFormats,
                        jintArray targets, jintArray formats) {
    Pipe *p = new Pipe();
    p->label = str(env, label);
    p->vs = str(env, vs);
    p->fs = str(env, fs);
    jint s[9];
    env->GetIntArrayRegion(state, 0, 9, s);
    p->mode = s[0];
    p->cull = s[1];
    p->wire = s[2];
    p->depthTest = s[3];
    p->compare = s[4];
    p->depthWrite = s[5];
    p->logic = s[6];
    p->wantsDepth = s[7];
    p->stride = s[8];
    p->targets.resize(env->GetArrayLength(targets) / 6);
    for (size_t i = 0; i < p->targets.size(); i++) env->GetIntArrayRegion(targets, (jsize)i * 6, 6, (jint *)&p->targets[i]);
    p->formats.resize(env->GetArrayLength(formats));
    env->GetIntArrayRegion(formats, 0, (jsize)p->formats.size(), (jint *)p->formats.data());
    p->biasConst = biasConst;
    p->biasSlope = biasSlope;
    auto text = [&](jobjectArray a, int i) {
        jstring t = (jstring)env->GetObjectArrayElement(a, i);
        std::string r = str(env, t);
        env->DeleteLocalRef(t);
        return r;
    };
    jint *info = env->GetIntArrayElements(attrInfo, nullptr);
    for (int i = 0; i < env->GetArrayLength(attrNames); i++) p->attrs.push_back({text(attrNames, i), info[i * 2], info[i * 2 + 1]});
    env->ReleaseIntArrayElements(attrInfo, info, JNI_ABORT);
    jint *tf = env->GetIntArrayElements(texelFormats, nullptr);
    for (int i = 0; i < env->GetArrayLength(texelNames); i++) p->texelFormats[text(texelNames, i)] = tf[i];
    env->ReleaseIntArrayElements(texelFormats, tf, JNI_ABORT);
    later([p] { compilePipe(p); });
    return (jlong)p;
}

JFN(jlong, newCompute)(JNIEnv *env, jclass, jstring label, jstring source) {
    Pipe *p = new Pipe();
    p->label = str(env, label);
    p->vs = str(env, source);
    p->compute = true;
    later([p] { compilePipe(p); });
    return (jlong)p;
}

// Minecraft 26.2 and later bring a Vulkan of their own
JFN(jlong, newPipelineFull)(JNIEnv *, jclass, jstring, jstring, jstring, jbyteArray, jbyteArray, jintArray, jfloat, jfloat, jobjectArray, jintArray, jintArray,
                            jobjectArray, jintArray, jintArray, jintArray) {
    return 0;
}

JFN(jboolean, pipelineOk)(JNIEnv *, jclass, jlong p) { return waitReady((Pipe *)p); }

JFN(jint, blockSize)(JNIEnv *, jclass) { return (jint)BLOCK_SIZE; }

// Hands a block of commands to the drawing thread and returns an empty one
JFN(jlong, submit)(JNIEnv *, jclass, jlong block, jint len) {
    if (block) {
        {
            std::lock_guard<std::mutex> g(subLock);
            subs.push_back({(uint8_t *)block, (size_t)len});
        }
        subCond.notify_one();
    }
    return (jlong)takeBlock();
}

JFN(jlong, done)(JNIEnv *, jclass) { return (jlong)completed.load(); }

JFN(jboolean, await)(JNIEnv *, jclass, jlong serial, jlong nanos) {
    // The first frames ask for frames before the first one: those are done
    if (serial <= 0 || completed.load() >= (uint64_t)serial) return JNI_TRUE;
    if (nanos <= 0) return JNI_FALSE;
    std::unique_lock<std::mutex> g(doneLock);
    auto ready = [&] { return completed.load() >= (uint64_t)serial; };
    // "Forever" would overflow the clock
    if (nanos > 1000000000ll * 3600) {
        doneCond.wait(g, ready);
        return JNI_TRUE;
    }
    return doneCond.wait_for(g, std::chrono::nanoseconds(nanos), ready);
}

JFN(jlong, gpuTime)(JNIEnv *, jclass) { return 0; }

JFN(void, vsync)(JNIEnv *, jclass, jboolean on) {
    if (vsyncOn.exchange(on) != (bool)on) chainOld = true;
}

// Copies pixels row by row; missing channels become 0, a missing alpha 1 (as OpenGL does)
JFN(void, copyPixels)(JNIEnv *, jclass, jlong src, jlong srcRow, jint sc, jlong dst, jlong dstRow, jint dc, jint w, jint h) {
    for (int y = 0; y < h; y++) {
        const uint8_t *s = (const uint8_t *)src + y * srcRow;
        uint8_t *d = (uint8_t *)dst + y * dstRow;
        if (sc == dc) {
            memcpy(d, s, (size_t)w * sc);
            continue;
        }
        for (int x = 0; x < w; x++, s += sc, d += dc) {
            for (int c = 0; c < dc; c++) d[c] = c < sc ? s[c] : c == 3 ? 255 : 0;
        }
    }
}
