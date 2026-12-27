// Crystall Metal: draws Minecraft directly with Metal, without OpenGL in between.
//
// How it works: the game thread only writes small commands into memory (see Recorder.java). A second
// thread, below, reads them and does the actual Metal work, so the game never waits for the driver.
//
// Coordinates: everything is kept the way OpenGL does it. The vertex shaders flip y, so row 0 of every
// render target is the bottom of the picture, as Minecraft expects; only presenting turns it around.
//
// Copyright (C) 2026 Nichtpino1. GPL-3.0-or-later, see LICENSE in the repository.

#import <CommonCrypto/CommonDigest.h>
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#if __has_include(<MetalFX/MetalFX.h>)
#import <MetalFX/MetalFX.h>
#endif
#include <dlfcn.h>
#include <TargetConditionals.h>
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#include <execinfo.h>
#include <signal.h>
#include <unistd.h>
#endif
#include <atomic>
#include <condition_variable>
#include <deque>
#include <jni.h>
#include <map>
#include <mutex>
#include <pthread.h>
#include <string>
#include <unordered_map>
#include <vector>

#include "translate.h"

#define LOG(fmt, ...) NSLog(@"[CrystallMetal] " fmt, ##__VA_ARGS__)
#define JFN(ret, name) extern "C" JNIEXPORT ret JNICALL Java_net_crystall_metal_CM_##name

static const int MAX_NAMES = 512;
static const int VERTEX_SLOT = 30;   // vertex data
static const int DEFAULT_SLOT = 29;  // zeros for attributes the vertex format does not have
static const int MAX_BUFFERS = 31, MAX_TEXTURES = 31, MAX_SAMPLERS = 16;
static const int PUSH_SLOT = 25;     // push constants (Minecraft 26.3 and later)
static const int MAX_VERTEX_BUFFERS = 4;
static const int MODE_FAN = 100;     // Metal has no triangle fans
static const int MAX_COLORS = 8;

// Metal's buffer index of a vertex buffer of Minecraft
static int vertexSlot(int i) { return i == 0 ? VERTEX_SLOT : DEFAULT_SLOT - i; }

static id<MTLDevice> dev;
static id<MTLCommandQueue> queue;
static CAMetalLayer *layer;
static id<MTLBuffer> zeroBuffer;
static id<MTLTexture> dummyTexture, dummyCube, dummyVolume, dummyDepth;
static id<MTLSamplerState> dummySampler;
static id<MTLLibrary> builtins;
static NSOperationQueue *compileQueue;

// ---------------------------------------------------------------- objects

struct Buf {
    id<MTLBuffer> b;
    uint8_t *p;
    uint64_t size, cap;
    uint32_t usage;
    uint64_t lastUse = 0;     // last frame that reads or writes it in its own order
    uint64_t lastUpload = 0;  // last frame with an upload in front of it
    std::map<uint64_t, id<MTLTexture>> texel;
};

struct Tex {
    id<MTLTexture> t;
    MTLPixelFormat pf;
    int w, h, layers, mips, bpp;
    bool depth;
    std::atomic<int> refs{1};
    uint64_t lastUse = 0;
    // A clear waits here until something is drawn: it then costs nothing (load action)
    bool clearPending = false;
    float cc[4] = {0, 0, 0, 0};
    float cd = 1;
};

struct View {
    Tex *tex;
    id<MTLTexture> t;
    int base, levels;
    bool none;  // a level smaller than one pixel: nothing can be drawn there
};

struct Samp {
    id<MTLSamplerState> s;
};

struct Bind {
    int name;
    bool tex;
    int texelFormat;  // 0: not a texel buffer
    int vs = -1, fs = -1;
    int vsSampler = -1, fsSampler = -1;
    cm::Texture::Kind kind = cm::Texture::FLAT;
};

// How one color attachment is written
struct Target {
    int mask, blend, bf[4];
    int op[2] = {0, 0};  // of color and alpha
};

struct Pipe {
    std::string label, vs, fs;
    int mode, cull, wire, depthTest, compare, depthWrite, logic, wantsDepth;
    std::vector<Target> targets;
    std::vector<int> formats;  // of the attachments it is compiled for in advance; empty: Minecraft's own
    float biasConst, biasSlope;
    std::vector<cm::Attribute> attrs;
    int stride;
    int strides[MAX_VERTEX_BUFFERS] = {0}, steps[MAX_VERTEX_BUFFERS] = {0};  // of the buffers after the first, and per-instance ones
    std::map<std::string, int> texelFormats;
    cm::Options opt;
    bool push = false;
    bool depthOnly = false;  // its fragment shader does nothing but let the depth through
    bool compute = false;    // no drawing: vs is a compute shader, its slots are the ones of the fragment shader
    int local[3] = {1, 1, 1};
    id<MTLComputePipelineState> kernel;

    std::vector<Bind> binds;
    MTLVertexDescriptor *vd;
    id<MTLFunction> vf, ff;
    std::unordered_map<uint64_t, id<MTLRenderPipelineState>> variants;
    std::mutex lock;
    std::atomic<int> state{0};  // 0 compiling, 1 ready, 2 failed
    // The version used last; only for the drawing thread
    uint64_t lastKey = 0;
    id<MTLRenderPipelineState> last;
};

// These are never destroyed: the drawing threads may still use them while the game ends
static std::mutex &readyLock = *new std::mutex;
static std::condition_variable &readyCond = *new std::condition_variable;

// ---------------------------------------------------------------- progress of the GPU

static std::atomic<uint64_t> completed{0};
static std::atomic<uint64_t> gpuNanos{0};
static std::mutex &doneLock = *new std::mutex;
static std::condition_variable &doneCond = *new std::condition_variable;

static void markDone(uint64_t serial) {
    std::lock_guard<std::mutex> g(doneLock);
    if (serial > completed.load()) completed.store(serial);
    doneCond.notify_all();
}

// ---------------------------------------------------------------- names of uniforms and samplers

static std::mutex &nameLock = *new std::mutex;
static std::unordered_map<std::string, int> &nameIds = *new std::unordered_map<std::string, int>;

static int nameId(const std::string &s) {
    std::lock_guard<std::mutex> g(nameLock);
    auto it = nameIds.find(s);
    if (it != nameIds.end()) return it->second;
    int id = (int)nameIds.size();
    if (id >= MAX_NAMES) {
        LOG(@"too many shader names, ignoring %s", s.c_str());
        return MAX_NAMES - 1;
    }
    nameIds[s] = id;
    return id;
}

// ---------------------------------------------------------------- buffer memory

static std::mutex &poolLock = *new std::mutex;
static std::map<uint64_t, std::vector<id<MTLBuffer>>> &pool = *new std::map<uint64_t, std::vector<id<MTLBuffer>>>;
static uint64_t poolBytes = 0;
static const uint64_t POOL_MAX = 96ull << 20;

static uint64_t sizeClass(uint64_t n) {
    if (n <= 256) return 256;
    uint64_t p = 256;
    while (p * 2 <= n) p *= 2;
    uint64_t step = p / 4;
    return (n + step - 1) / step * step;
}

static id<MTLBuffer> takeMemory(uint64_t cap) {
    {
        std::lock_guard<std::mutex> g(poolLock);
        auto it = pool.find(cap);
        if (it != pool.end() && !it->second.empty()) {
            id<MTLBuffer> b = it->second.back();
            it->second.pop_back();
            poolBytes -= cap;
            return b;
        }
    }
    return [dev newBufferWithLength:cap options:MTLResourceStorageModeShared];
}

static void giveMemory(id<MTLBuffer> b, uint64_t cap) {
    std::lock_guard<std::mutex> g(poolLock);
    if (cap > (16ull << 20) || poolBytes + cap > POOL_MAX) return;
    pool[cap].push_back(b);
    poolBytes += cap;
}

static Buf *newBuf(uint64_t size, uint32_t usage) {
    uint64_t cap = sizeClass(size);
    id<MTLBuffer> b = takeMemory(cap);
    if (!b) return nullptr;
    Buf *o = new Buf();
    o->b = b;
    o->p = (uint8_t *)b.contents;
    o->size = size;
    o->cap = cap;
    o->usage = usage;
    return o;
}

// ---------------------------------------------------------------- pipelines

static void addBinds(Pipe *p, const cm::Shader &s, bool vertex) {
    auto find = [&](const std::string &name, bool tex) -> Bind & {
        int id = nameId(name);
        for (auto &b : p->binds) {
            if (b.name == id && b.tex == tex) return b;
        }
        Bind b;
        b.name = id;
        b.tex = tex;
        auto it = p->texelFormats.find(name);
        b.texelFormat = tex && it != p->texelFormats.end() ? it->second : 0;
        p->binds.push_back(b);
        return p->binds.back();
    };
    for (size_t i = 0; i < s.buffers.size(); i++) (vertex ? find(s.buffers[i], false).vs : find(s.buffers[i], false).fs) = (int)i;
    for (size_t i = 0; i < s.textures.size(); i++) {
        Bind &b = find(s.textures[i].name, true);
        (vertex ? b.vs : b.fs) = (int)i;
        (vertex ? b.vsSampler : b.fsSampler) = s.textures[i].sampler;
        b.kind = s.textures[i].kind;
    }
}

static id<MTLFunction> compileMSL(const std::string &src, const std::string &label, const char *stage) {
    MTLCompileOptions *o = [MTLCompileOptions new];
    o.languageVersion = MTLLanguageVersion2_4;
    o.preserveInvariance = YES;
    // Shader packs look for numbers that are none (isnan) and throw away the picture of the last frame then. Metal's fast
    // way to calculate takes it for granted that there are none and may leave such a check out
    bool careful = src.find("isnan") != std::string::npos || src.find("isinf") != std::string::npos;
#if defined(__IPHONE_18_0) || defined(__MAC_15_0)
    if (@available(iOS 18.0, macOS 15.0, *)) o.mathMode = MTLMathModeRelaxed;
    else
#endif
    if (careful) o.fastMathEnabled = NO;
    NSError *err = nil;
    id<MTLLibrary> lib = [dev newLibraryWithSource:[NSString stringWithUTF8String:src.c_str()] options:o error:&err];
    if (!lib) {
        LOG(@"%s %s shader: %@\n%s", label.c_str(), stage, err.localizedDescription, src.c_str());
        return nil;
    }
    return [lib newFunctionWithName:@"main0"];
}

// The pixel formats of a render pass
struct Formats {
    int n = 0;
    MTLPixelFormat color[MAX_COLORS], depth = MTLPixelFormatInvalid;
    uint64_t key = 0;
    void finish() {
        key = depth;
        for (int i = 0; i < n; i++) key = key * 1099511628211ull + color[i] + 1;
    }
};

static id<MTLRenderPipelineState> variant(Pipe *p, const Formats &f) {
    uint64_t key = f.key;
    std::lock_guard<std::mutex> g(p->lock);
    auto it = p->variants.find(key);
    if (it != p->variants.end()) return it->second;
    MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
    d.label = [NSString stringWithUTF8String:p->label.c_str()];
    d.vertexFunction = p->vf;
    // Without colors to write the graphics chip can leave the fragment shader out
    d.fragmentFunction = f.n == 0 && p->depthOnly ? nil : p->ff;
    d.vertexDescriptor = p->vd;
    d.depthAttachmentPixelFormat = f.depth;
    for (int i = 0; i < f.n; i++) {
        MTLRenderPipelineColorAttachmentDescriptor *c = d.colorAttachments[i];
        c.pixelFormat = f.color[i];
        if (f.color[i] == MTLPixelFormatInvalid) continue;
        // What the shader does not write stays as it is
        Target t = i < (int)p->targets.size() ? p->targets[i] : Target{0, 0, {1, 0, 1, 0}, {0, 0}};
        c.writeMask = t.mask;
        if (t.blend && t.mask && !p->logic) {
            c.blendingEnabled = YES;
            c.sourceRGBBlendFactor = (MTLBlendFactor)t.bf[0];
            c.destinationRGBBlendFactor = (MTLBlendFactor)t.bf[1];
            c.sourceAlphaBlendFactor = (MTLBlendFactor)t.bf[2];
            c.destinationAlphaBlendFactor = (MTLBlendFactor)t.bf[3];
            c.rgbBlendOperation = (MTLBlendOperation)t.op[0];
            c.alphaBlendOperation = (MTLBlendOperation)t.op[1];
        }
    }
    NSError *err = nil;
    id<MTLRenderPipelineState> s = [dev newRenderPipelineStateWithDescriptor:d error:&err];
    if (!s) LOG(@"pipeline %s: %@", p->label.c_str(), err.localizedDescription);
    p->variants[key] = s;
    return s;
}

// ---- translated shaders are kept on disk: translating them takes much longer than reading them

static const int CACHE_VERSION = 2;  // to be raised when the translator (translate.cpp) changes what it writes
static NSString *cacheFolder;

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

static std::string cacheKey(Pipe *p) {
    if (!cacheFolder) return "";
    Packer k;
    k.i(CACHE_VERSION);
    k.t(p->vs);
    k.t(p->fs);
    for (auto &a : p->attrs) {
        k.t(a.name);
        k.i(a.format), k.i(a.offset), k.i(a.slot), k.i(a.location);
    }
    const cm::Options &o = p->opt;
    k.i(o.points), k.i(o.orReverse), k.i(o.zeroToOne), k.i(o.pushSlot), k.i(TARGET_OS_IPHONE);
    if (o.mirrored) k.i(1);
    if (p->compute) k.i(2);
    for (auto &w : o.spirv) k.t(std::string((const char *)w.data(), w.size() * 4));
    for (auto &b : o.bindings) k.t(b);
    unsigned char h[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(k.s.data(), (CC_LONG)k.s.size(), h);
    char name[41];
    for (int i = 0; i < 20; i++) snprintf(name + i * 2, 3, "%02x", h[i]);
    return name;
}

static bool readCache(const std::string &key, cm::Program &out) {
    if (key.empty()) return false;
    NSData *d = [NSData dataWithContentsOfFile:[cacheFolder stringByAppendingPathComponent:@(key.c_str())]];
    if (d.length < 40) return false;
    // The end is a checksum: a damaged file is the same as none
    NSUInteger n = d.length - CC_SHA256_DIGEST_LENGTH;
    unsigned char h[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(d.bytes, (CC_LONG)n, h);
    if (memcmp(h, (const char *)d.bytes + n, sizeof h)) return false;
    Unpacker u = {(const char *)d.bytes, (const char *)d.bytes + n};
    cm::Program g;
    for (cm::Shader *s : {&g.vertex, &g.fragment}) {
        s->msl = u.t();
        for (int64_t k = u.count(); k > 0 && u.ok; k--) s->buffers.push_back(u.t());
        for (int64_t k = u.count(); k > 0 && u.ok; k--) {
            cm::Texture t;
            t.name = u.t();
            t.kind = (cm::Texture::Kind)u.i();
            t.sampler = (int)u.i();
            s->textures.push_back(t);
        }
    }
    for (int64_t k = u.count(); k > 0 && u.ok; k--) {
        cm::Input in;
        in.location = (int)u.i();
        in.attribute = (int)u.i();
        in.isInt = u.i();
        in.isUint = u.i();
        g.inputs.push_back(in);
    }
    g.push = u.i();
    for (int &l : g.local) l = (int)u.i();
    if (!u.ok) return false;
    out = std::move(g);
    return true;
}

static void writeCache(const std::string &key, const cm::Program &g) {
    if (key.empty()) return;
    Packer w;
    for (const cm::Shader *s : {&g.vertex, &g.fragment}) {
        w.t(s->msl);
        w.i((int64_t)s->buffers.size());
        for (auto &b : s->buffers) w.t(b);
        w.i((int64_t)s->textures.size());
        for (auto &t : s->textures) {
            w.t(t.name);
            w.i(t.kind);
            w.i(t.sampler);
        }
    }
    w.i((int64_t)g.inputs.size());
    for (auto &in : g.inputs) w.i(in.location), w.i(in.attribute), w.i(in.isInt), w.i(in.isUint);
    w.i(g.push);
    for (int l : g.local) w.i(l);
    unsigned char h[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(w.s.data(), (CC_LONG)w.s.size(), h);
    w.s.append((const char *)h, sizeof h);
    [[NSData dataWithBytes:w.s.data() length:w.s.size()] writeToFile:[cacheFolder stringByAppendingPathComponent:@(key.c_str())] atomically:YES];
}

static void openCache() {
    NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    if (!caches) return;
    NSString *f = [caches stringByAppendingPathComponent:@"crystall-metal"];
    NSFileManager *m = NSFileManager.defaultManager;
    // Trying many packs leaves many files: start again before they take much space
    if ([m contentsOfDirectoryAtPath:f error:nil].count > 3000) [m removeItemAtPath:f error:nil];
    if ([m createDirectoryAtPath:f withIntermediateDirectories:YES attributes:nil error:nil]) cacheFolder = f;
}

static void compileCompute(Pipe *p) {
    @autoreleasepool {
        cm::Program prog;
        std::string error, key = cacheKey(p);
        bool known = readCache(key, prog);
        if (!known && !cm::translateCompute(p->vs, p->opt, prog, error)) {
            LOG(@"%s: %s", p->label.c_str(), error.c_str());
        } else {
            addBinds(p, prog.vertex, false);
            memcpy(p->local, prog.local, sizeof p->local);
            NSError *err = nil;
            id<MTLFunction> f = compileMSL(prog.vertex.msl, p->label, "compute");
            if (f) p->kernel = [dev newComputePipelineStateWithFunction:f error:&err];
            if (err && !p->kernel) LOG(@"compute pipeline %s: %@", p->label.c_str(), err.localizedDescription);
            if (!known && p->kernel) writeCache(key, prog);
            std::string().swap(p->vs);
        }
        std::lock_guard<std::mutex> g(readyLock);
        p->state = p->kernel ? 1 : 2;
        readyCond.notify_all();
    }
}

static void compilePipe(Pipe *p) {
    @autoreleasepool {
        bool ok = false;
        cm::Program prog;
        std::string error;
        cm::Options &opt = p->opt;
        opt.pushSlot = PUSH_SLOT;
        opt.points = p->mode == MTLPrimitiveTypePoint;
        opt.orReverse = p->logic == 1;
        std::string key = cacheKey(p);
        bool known = readCache(key, prog);
        if (!known && !cm::translate(p->vs, p->fs, p->attrs, opt, prog, error)) {
            LOG(@"%s: %s", p->label.c_str(), error.c_str());
        } else {
            p->push = prog.push;
            addBinds(p, prog.vertex, true);
            addBinds(p, prog.fragment, false);
            MTLVertexDescriptor *vd = [MTLVertexDescriptor vertexDescriptor];
            bool defaults = false;
            for (auto &in : prog.inputs) {
                MTLVertexAttributeDescriptor *a = vd.attributes[in.location];
                if (in.attribute >= 0) {
                    a.format = (MTLVertexFormat)p->attrs[in.attribute].format;
                    a.offset = p->attrs[in.attribute].offset;
                    int slot = p->attrs[in.attribute].slot;
                    a.bufferIndex = vertexSlot(slot);
                    MTLVertexBufferLayoutDescriptor *l = vd.layouts[vertexSlot(slot)];
                    l.stride = slot ? p->strides[slot] : p->stride;
                    if (p->steps[slot]) {
                        l.stepFunction = MTLVertexStepFunctionPerInstance;
                        l.stepRate = p->steps[slot];
                    }
                } else {
                    a.format = in.isInt ? MTLVertexFormatInt4 : in.isUint ? MTLVertexFormatUInt4 : MTLVertexFormatFloat4;
                    a.offset = 0;
                    a.bufferIndex = DEFAULT_SLOT;
                    defaults = true;
                }
            }
            if (defaults) {
                vd.layouts[DEFAULT_SLOT].stride = 16;
                vd.layouts[DEFAULT_SLOT].stepFunction = MTLVertexStepFunctionConstant;
                vd.layouts[DEFAULT_SLOT].stepRate = 0;
            }
            p->vd = vd;
            p->vf = compileMSL(prog.vertex.msl, p->label, "vertex");
            p->ff = compileMSL(prog.fragment.msl, p->label, "fragment");
            const std::string &m = prog.fragment.msl;
            p->depthOnly = m.find("discard_fragment") == std::string::npos && m.find("[[depth") == std::string::npos;
            if (!known && p->vf && p->ff) writeCache(key, prog);
            // Not needed any more, and with a shader pack it is a lot of text
            std::string().swap(p->vs);
            std::string().swap(p->fs);
            Formats f;
            if (p->formats.empty()) {
                f.n = 1;
                f.color[0] = MTLPixelFormatRGBA8Unorm;
            } else {
                f.n = std::min(MAX_COLORS, (int)p->formats.size());
                for (int i = 0; i < f.n; i++) f.color[i] = (MTLPixelFormat)p->formats[i];
            }
            if (p->wantsDepth) f.depth = MTLPixelFormatDepth32Float;
            f.finish();
            ok = p->vf && p->ff && variant(p, f);
        }
        std::lock_guard<std::mutex> g(readyLock);
        p->state = ok ? 1 : 2;
        readyCond.notify_all();
    }
}

static bool waitReady(Pipe *p) {
    int s = p->state.load(std::memory_order_acquire);
    if (s) return s == 1;
    std::unique_lock<std::mutex> g(readyLock);
    readyCond.wait(g, [&] { return p->state.load() != 0; });
    return p->state.load() == 1;
}

// ---------------------------------------------------------------- the drawing thread

enum Op {
    OP_BEGIN = 1, OP_END, OP_PIPELINE, OP_UNIFORM, OP_TEXTURE, OP_SCISSOR, OP_VB, OP_IB, OP_DRAWI, OP_DRAW, OP_CLEAR,
    OP_WRITE_BUF, OP_COPY_BUF, OP_WRITE_TEX, OP_TEX_TO_BUF, OP_TEX_TO_TEX, OP_PRESENT, OP_DELETE, OP_COMMIT, OP_BEGIN_MULTI,
    OP_MIPS, OP_CLEAR_FLOAT,
    // Minecraft 26.2 and later
    OP_BEGIN_PASS, OP_VERTICES_AT, OP_DRAWI_FULL, OP_DRAW_FULL, OP_DRAWI_INDIRECT, OP_DRAW_INDIRECT, OP_PUSH, OP_CLEAR_AREA, OP_VIEWPORT,
    OP_DISPATCH, OP_UPSCALE
};
enum Kind { K_BUF = 1, K_TEX, K_VIEW, K_SAMP, K_PIPE, K_MEMORY };

struct Garbage {
    uint64_t serial;
    int kind;
    void *ptr;
    id<MTLBuffer> memory;
    uint64_t cap;
    id<MTLTexture> texture = nil;
};

static uint64_t cur = 1;
static std::deque<Garbage> &garbage = *new std::deque<Garbage>;
static id<MTLCommandBuffer> cbMain, cbPre;
static id<MTLBlitCommandEncoder> blit, preBlit;
static id<MTLRenderCommandEncoder> enc;

struct Bound {
    void *a = nullptr;
    uint64_t off = 0;
};

// What the open encoder has set, so nothing is set twice
static struct {
    Tex *color[MAX_COLORS], *depth;
    int n;
    Formats formats;
    int level, w, h;
    void *pso, *ds, *index;
    int cull, wire;
    float biasC, biasS;
    MTLScissorRect sc;
    int view[4];
    int push;
    Bound vb[MAX_BUFFERS], fb[MAX_BUFFERS], vt[MAX_TEXTURES], ft[MAX_TEXTURES], vs[MAX_SAMPLERS], fs[MAX_SAMPLERS];
} es;

// What Minecraft asked for in this pass
static struct {
    View *color[MAX_COLORS], *depth;
    int n;
    Pipe *pipe;
    bool scissor;
    int sx, sy, sw, sh;
    Buf *vb, *ib;
    uint64_t vbOff;
    Buf *more[MAX_VERTEX_BUFFERS];
    uint64_t moreOff[MAX_VERTEX_BUFFERS];
    bool area;  // draws only into a part of the picture
    int ax, ay, aw, ah;
    int view[4];  // where the picture goes; no width: everywhere
    uint8_t push[256];
    int pushLength, pushNumber;
    int ibType;
    bool texDirty;
    // Color attachments this pass covers completely: what was in them does not have to be read first.
    // The second ones have no alpha of their own, it has to become 1.
    int whole, wholeOne;
    // Since the last draw only the buffers changed
    bool clean;
    int changed[8], changes;
    Buf *drawnVb;
    uint64_t drawnOff;
} ps;

static struct {
    uint64_t pass = 0;
    Buf *b = nullptr;
    uint64_t off = 0;
} uniforms[MAX_NAMES];
static struct {
    uint64_t pass = 0;
    View *v = nullptr;
    Samp *s = nullptr;
} textures[MAX_NAMES];
static uint64_t passNo = 1;
static int vertexName = -1;

static id<MTLDepthStencilState> depthStates[8][2];

static id<MTLDepthStencilState> depthState(int compare, int write) {
    id<MTLDepthStencilState> s = depthStates[compare][write];
    if (!s) {
        MTLDepthStencilDescriptor *d = [MTLDepthStencilDescriptor new];
        d.depthCompareFunction = (MTLCompareFunction)compare;
        d.depthWriteEnabled = write;
        s = depthStates[compare][write] = [dev newDepthStencilStateWithDescriptor:d];
    }
    return s;
}

// Everything used stays alive until the GPU is done with it (see garbage), so Metal does not have to retain it
static id<MTLCommandBuffer> newCommands(NSString *label) {
    MTLCommandBufferDescriptor *d = [MTLCommandBufferDescriptor new];
    d.retainedReferences = NO;
    id<MTLCommandBuffer> c = [queue commandBufferWithDescriptor:d];
    c.label = label;
    return c;
}

static id<MTLCommandBuffer> mainCommands() {
    if (!cbMain) cbMain = newCommands(@"frame");
    return cbMain;
}

static void commitUploads();
// Only for tests: every step on its own, with its time
static bool timed = getenv("CRYSTALL_PASSES") != nullptr;
static int stepNow, framesTimed;
static std::map<std::string, std::pair<double, int>> &steps = *new std::map<std::string, std::pair<double, int>>;
static void timeStep(const std::string &what) {
    if (!timed || !cbMain) return;
    commitUploads();
    id<MTLCommandBuffer> c = cbMain;
    cbMain = nil;
    [c commit];
    [c waitUntilCompleted];
    char n[8];
    snprintf(n, sizeof n, "%02d ", stepNow++);
    auto &s = steps[n + what];
    s.first += (c.GPUEndTime - c.GPUStartTime) * 1000;
    s.second++;
}

static void endRender(bool keepDepth = true) {
    if (enc) {
        if (es.depth) {
            [enc setDepthStoreAction:keepDepth ? MTLStoreActionStore : MTLStoreActionDontCare];
            if (!keepDepth) es.depth->clearPending = true;
        }
        [enc endEncoding];
        enc = nil;
        if (timed) {
            std::string w = std::to_string(es.w) + "x" + std::to_string(es.h) + (es.depth ? " depth" : "");
            for (int i = 0; i < es.n; i++) w += es.color[i] ? " " + std::string(es.color[i]->t.label.UTF8String ?: "?") : " -";
            timeStep(w);
        }
    }
}

static void endBlit() {
    if (blit) {
        [blit endEncoding];
        blit = nil;
        timeStep("copy");
    }
}

static id<MTLBlitCommandEncoder> mainBlit() {
    endRender();
    if (!blit) blit = [mainCommands() blitCommandEncoder];
    return blit;
}

// Uploads that nothing in this frame has looked at yet run before the frame: the render pass can stay open
static id<MTLBlitCommandEncoder> uploadBlit(uint64_t lastUse) {
    if (lastUse == cur) return mainBlit();
    if (!preBlit) {
        cbPre = newCommands(@"uploads");
        preBlit = [cbPre blitCommandEncoder];
    }
    return preBlit;
}

static void beginRender(Tex *const *colors, int n, int level, Tex *depth, int whole = 0, int wholeOne = 0) {
    endRender();
    endBlit();
    MTLRenderPassDescriptor *d = [MTLRenderPassDescriptor renderPassDescriptor];
    Formats f;
    f.n = n;
    for (int i = 0; i < n; i++) {
        Tex *color = colors[i];
        if (!color) {
            f.color[i] = MTLPixelFormatInvalid;
            continue;
        }
        f.color[i] = color->pf;
        MTLRenderPassColorAttachmentDescriptor *c = d.colorAttachments[i];
        c.texture = color->t;
        c.level = level;
        c.storeAction = MTLStoreActionStore;
        c.loadAction = MTLLoadActionLoad;
        if ((whole | wholeOne) >> i & 1) {
            // Loading the old picture from memory is the most expensive part of a pass on Apple's chips
            c.loadAction = wholeOne >> i & 1 ? MTLLoadActionClear : MTLLoadActionDontCare;
            c.clearColor = MTLClearColorMake(0, 0, 0, 1);
            if (level == 0) color->clearPending = false;
        } else if (color->clearPending && level == 0) {
            c.loadAction = MTLLoadActionClear;
            c.clearColor = MTLClearColorMake(color->cc[0], color->cc[1], color->cc[2], color->cc[3]);
            color->clearPending = false;
        }
        color->lastUse = cur;
    }
    if (depth) {
        f.depth = depth->pf;
        d.depthAttachment.texture = depth->t;
        d.depthAttachment.level = n ? level : 0;
        d.depthAttachment.storeAction = MTLStoreActionUnknown;  // see endRender
        d.depthAttachment.loadAction = MTLLoadActionLoad;
        if (depth->clearPending) {
            d.depthAttachment.loadAction = MTLLoadActionClear;
            d.depthAttachment.clearDepth = depth->cd;
            depth->clearPending = false;
        }
        depth->lastUse = cur;
    }
    f.finish();
    enc = [mainCommands() renderCommandEncoderWithDescriptor:d];
    es = {};
    for (int i = 0; i < n; i++) es.color[i] = colors[i];
    es.n = n;
    es.formats = f;
    es.depth = depth;
    es.level = level;
    Tex *any = depth;
    for (int i = 0; i < n && (i == 0 || !colors[i - 1]); i++) any = colors[i] ? colors[i] : any;
    es.w = std::max(1, any->w >> level);
    es.h = std::max(1, any->h >> level);
    es.sc = {0, 0, (NSUInteger)es.w, (NSUInteger)es.h};
    es.cull = es.wire = -1;
    [enc setFrontFacingWinding:MTLWindingClockwise];  // y is flipped, so the winding is too
}

static void flushClear(Tex *t) {
    if (!t->clearPending) return;
    beginRender(&t, t->depth ? 0 : 1, 0, t->depth ? t : nullptr);
    endRender();
}

// ---- clearing a part of the picture, or while drawing

static std::map<uint64_t, id<MTLRenderPipelineState>> &clearPipes = *new std::map<uint64_t, id<MTLRenderPipelineState>>;

static id<MTLRenderPipelineState> clearPipe(MTLPixelFormat color, MTLPixelFormat depth, bool writeColor) {
    uint64_t key = (uint64_t)color << 32 | (uint64_t)depth << 1 | writeColor;
    id<MTLRenderPipelineState> s = clearPipes[key];
    if (!s) {
        MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
        d.vertexFunction = [builtins newFunctionWithName:@"cm_full"];
        d.fragmentFunction = [builtins newFunctionWithName:@"cm_clear"];
        d.colorAttachments[0].pixelFormat = color;
        d.colorAttachments[0].writeMask = writeColor ? MTLColorWriteMaskAll : MTLColorWriteMaskNone;
        d.depthAttachmentPixelFormat = depth;
        NSError *err = nil;
        s = clearPipes[key] = [dev newRenderPipelineStateWithDescriptor:d error:&err];
        if (!s) LOG(@"clear pipeline: %@", err);
    }
    return s;
}

static void setScissor(int x, int y, int w, int h) {
    int x1 = std::min(std::max(x, 0), es.w), y1 = std::min(std::max(y, 0), es.h);
    int x2 = std::min(std::max(x + w, x1), es.w), y2 = std::min(std::max(y + h, y1), es.h);
    MTLScissorRect r = {(NSUInteger)x1, (NSUInteger)y1, (NSUInteger)(x2 - x1), (NSUInteger)(y2 - y1)};
    if (!memcmp(&r, &es.sc, sizeof r)) return;
    es.sc = r;
    if (r.width && r.height) [enc setScissorRect:r];
}

static void clearQuad(const float *color, const float *depth, int x, int y, int w, int h) {
    id<MTLRenderPipelineState> s = clearPipe(es.n ? es.color[0]->pf : MTLPixelFormatInvalid,
                                             es.depth ? es.depth->pf : MTLPixelFormatInvalid, color != nullptr);
    if (!s) return;
    if (es.view[2]) {
        [enc setViewport:(MTLViewport){0, 0, (double)es.w, (double)es.h, 0, 1}];
        es.view[2] = 0;
    }
    setScissor(x, y, w, h);
    if (!es.sc.width || !es.sc.height) return;
    float z[4] = {depth ? *depth : 0, 0, 0, 0}, none[4] = {0, 0, 0, 0};
    id<MTLDepthStencilState> ds = depthState(7, depth ? 1 : 0);
    [enc setRenderPipelineState:s];
    [enc setDepthStencilState:ds];
    [enc setCullMode:MTLCullModeNone];
    [enc setTriangleFillMode:MTLTriangleFillModeFill];
    [enc setDepthBias:0 slopeScale:0 clamp:0];
    [enc setVertexBytes:z length:16 atIndex:0];
    [enc setFragmentBytes:color ? color : none length:16 atIndex:0];
    [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    es.pso = es.ds = nullptr;
    es.cull = es.wire = -1;
    es.biasC = es.biasS = 0;
    es.vb[0] = es.fb[0] = Bound();
}

// ---- drawing

static void ensureRender() {
    Tex *colors[MAX_COLORS], *c = nullptr, *d = ps.depth ? ps.depth->tex : nullptr;
    bool same = enc && es.n == ps.n && (!d || es.depth == d), clear = false;
    for (int i = 0; i < ps.n; i++) {
        c = colors[i] = ps.color[i] ? ps.color[i]->tex : nullptr;
        same = same && es.color[i] == c;
        clear = clear || (c && c->clearPending);
    }
    int level = ps.n && ps.color[0] ? ps.color[0]->base : 0;
    if (same && es.level == level && !((ps.n != 1 || !c) && (clear || (d && d->clearPending)))) {
        ps.whole = ps.wholeOne = 0;
        if (ps.n != 1 || !c) return;
        bool cc = c->clearPending, cd = d && d->clearPending;
        if (cc || cd) {
            clearQuad(cc ? c->cc : nullptr, cd ? &d->cd : nullptr, 0, 0, es.w, es.h);
            c->clearPending = false;
            if (d) d->clearPending = false;
        }
        return;
    }
    beginRender(colors, ps.n, level, d, ps.whole, ps.wholeOne);
    ps.whole = ps.wholeOne = 0;  // if it has to start again, it goes on with what is drawn
}

// Bytes per pixel
static int pixelSize(int f) {
    if (f == 10 || f == 12 || f == 13 || f == 14 || f == 253) return 1;
    if ((f >= 20 && f <= 34) || f == 250) return 2;
    if (f >= 103 && f <= 115) return 8;
    if (f >= 123 && f <= 125) return 16;
    return 4;
}

static id<MTLTexture> texelView(Buf *b, int format, uint64_t off) {
    if (b->texel.size() > 64) {
        for (auto &x : b->texel) garbage.push_back({cur, K_MEMORY, nullptr, nil, 0, x.second});
        b->texel.clear();
    }
    id<MTLTexture> t = b->texel[off << 10 | format];
    if (!t) {
        MTLPixelFormat pf = (MTLPixelFormat)format;
        NSUInteger bpp = pixelSize(format);
        NSUInteger align = [dev minimumTextureBufferAlignmentForPixelFormat:pf];
        off = off / align * align;
        NSUInteger row = std::min<uint64_t>((b->cap - off) / align * align, (64ull << 20) * bpp);
        MTLTextureDescriptor *d = [MTLTextureDescriptor textureBufferDescriptorWithPixelFormat:pf
                                                                                         width:row / bpp
                                                                               resourceOptions:MTLResourceStorageModeShared
                                                                                         usage:MTLTextureUsageShaderRead];
        t = b->texel[off << 10 | format] = [b->b newTextureWithDescriptor:d offset:off bytesPerRow:row];
    }
    return t;
}

static bool passAttachment(Tex *t) {
    for (int i = 0; i < ps.n; i++) {
        if (ps.color[i] && t == ps.color[i]->tex) return true;
    }
    return ps.depth && t == ps.depth->tex;
}

static void vertexBuffer(id<MTLBuffer> b, uint64_t off, int slot) {
    void *v = (__bridge void *)b;
    Bound &o = es.vb[slot];
    if (o.a != v) [enc setVertexBuffer:b offset:off atIndex:slot];
    else if (o.off != off) [enc setVertexBufferOffset:off atIndex:slot];
    o = {v, off};
}

static void fragmentBuffer(id<MTLBuffer> b, uint64_t off, int slot) {
    void *v = (__bridge void *)b;
    Bound &o = es.fb[slot];
    if (o.a != v) [enc setFragmentBuffer:b offset:off atIndex:slot];
    else if (o.off != off) [enc setFragmentBufferOffset:off atIndex:slot];
    o = {v, off};
}

// The world is thousands of draws that differ only in their buffers
static bool prepareSame() {
    if (!ps.clean || !enc) return false;
    Pipe *p = ps.pipe;
    for (int i = 0; i < ps.changes; i++) {
        for (auto &b : p->binds) {
            if (b.name == ps.changed[i] && b.tex && b.texelFormat) return false;
        }
    }
    if (ps.vb != ps.drawnVb || ps.vbOff != ps.drawnOff) {
        if (!ps.vb) return false;
        ps.vb->lastUse = cur;
        vertexBuffer(ps.vb->b, ps.vbOff, VERTEX_SLOT);
        for (auto &b : p->binds) {
            if (b.name != vertexName || b.tex) continue;
            if (b.vs >= 0) vertexBuffer(ps.vb->b, ps.vbOff, b.vs);
            if (b.fs >= 0) fragmentBuffer(ps.vb->b, ps.vbOff, b.fs);
        }
        ps.drawnVb = ps.vb;
        ps.drawnOff = ps.vbOff;
    }
    for (int i = 0; i < ps.changes; i++) {
        int name = ps.changed[i];
        for (auto &b : p->binds) {
            if (b.name != name || b.tex) continue;
            Buf *x = uniforms[name].b;
            x->lastUse = cur;
            if (b.vs >= 0) vertexBuffer(x->b, uniforms[name].off, b.vs);
            if (b.fs >= 0) fragmentBuffer(x->b, uniforms[name].off, b.fs);
        }
    }
    ps.changes = 0;
    return true;
}

static bool prepare() {
    if (prepareSame()) return true;
    ps.clean = false;
    Pipe *p = ps.pipe;
    if (!p || (!ps.n && !ps.depth) || !waitReady(p)) return false;
    if (ps.scissor && (ps.sw <= 0 || ps.sh <= 0)) return false;
    if (ps.texDirty || !enc) {
        for (auto &b : p->binds) {
            if (!b.tex || b.texelFormat || textures[b.name].pass != passNo || !textures[b.name].v) continue;
            Tex *t = textures[b.name].v->tex;
            if (passAttachment(t)) continue;
            if (t->clearPending) flushClear(t);
            bool open = enc && t == es.depth;
            for (int i = 0; enc && i < es.n; i++) open = open || t == es.color[i];
            if (open) endRender();
        }
        ps.texDirty = false;
    }
    ensureRender();
    if (!p->last || p->lastKey != es.formats.key) {
        p->last = variant(p, es.formats);
        p->lastKey = es.formats.key;
    }
    id<MTLRenderPipelineState> s = p->last;
    if (!s) return false;
    if (es.pso != (__bridge void *)s) {
        es.pso = (__bridge void *)s;
        [enc setRenderPipelineState:s];
    }
    bool test = p->depthTest && ps.depth;
    id<MTLDepthStencilState> ds = depthState(test ? p->compare : 7, test && p->depthWrite ? 1 : 0);
    if (es.ds != (__bridge void *)ds) {
        es.ds = (__bridge void *)ds;
        [enc setDepthStencilState:ds];
    }
    if (es.cull != p->cull) {
        es.cull = p->cull;
        [enc setCullMode:p->cull ? MTLCullModeBack : MTLCullModeNone];
    }
    if (es.wire != p->wire) {
        es.wire = p->wire;
        [enc setTriangleFillMode:p->wire ? MTLTriangleFillModeLines : MTLTriangleFillModeFill];
    }
    if (es.biasC != p->biasConst || es.biasS != p->biasSlope) {
        es.biasC = p->biasConst;
        es.biasS = p->biasSlope;
        [enc setDepthBias:p->biasConst slopeScale:p->biasSlope clamp:0];
    }
    int whole[4] = {0, 0, es.w, es.h};
    const int *view = ps.view[2] > 0 && ps.view[3] > 0 ? ps.view : whole;
    if (memcmp(view, es.view[2] ? es.view : whole, sizeof whole)) {
        [enc setViewport:(MTLViewport){(double)view[0], (double)view[1], (double)view[2], (double)view[3], 0, 1}];
        memcpy(es.view, view, sizeof whole);
    }
    if (ps.scissor) setScissor(ps.sx, ps.sy, ps.sw, ps.sh);
    else if (ps.area) setScissor(ps.ax, ps.ay, ps.aw, ps.ah);
    else setScissor(0, 0, es.w, es.h);
    if (!es.sc.width || !es.sc.height) return false;

    for (auto &b : p->binds) {
        if (b.tex) {
            id<MTLTexture> t = nil;
            id<MTLSamplerState> sm = nil;
            if (b.texelFormat) {
                if (uniforms[b.name].pass == passNo) {
                    Buf *u = uniforms[b.name].b;
                    u->lastUse = cur;
                    t = texelView(u, b.texelFormat, uniforms[b.name].off);
                }
            } else if (textures[b.name].pass == passNo && textures[b.name].v) {
                View *v = textures[b.name].v;
                v->tex->lastUse = cur;
                t = v->t;
                sm = textures[b.name].s ? textures[b.name].s->s : nil;
            }
            if (!t) t = b.kind == cm::Texture::CUBE ? dummyCube : b.kind == cm::Texture::VOLUME ? dummyVolume : b.kind == cm::Texture::DEPTH ? dummyDepth : dummyTexture;
            void *tp = (__bridge void *)t;
            if (b.vs >= 0 && es.vt[b.vs].a != tp) {
                es.vt[b.vs].a = tp;
                [enc setVertexTexture:t atIndex:b.vs];
            }
            if (b.fs >= 0 && es.ft[b.fs].a != tp) {
                es.ft[b.fs].a = tp;
                [enc setFragmentTexture:t atIndex:b.fs];
            }
            if (b.texelFormat) continue;
            if (!sm) sm = dummySampler;
            void *sp = (__bridge void *)sm;
            if (b.vsSampler >= 0 && b.vsSampler < MAX_SAMPLERS && es.vs[b.vsSampler].a != sp) {
                es.vs[b.vsSampler].a = sp;
                [enc setVertexSamplerState:sm atIndex:b.vsSampler];
            }
            if (b.fsSampler >= 0 && b.fsSampler < MAX_SAMPLERS && es.fs[b.fsSampler].a != sp) {
                es.fs[b.fsSampler].a = sp;
                [enc setFragmentSamplerState:sm atIndex:b.fsSampler];
            }
        } else {
            id<MTLBuffer> u = zeroBuffer;
            uint64_t off = 0;
            if (b.name == vertexName) {
                // Shaders that look at the other corners of their quad read the vertices as plain memory
                if (ps.vb) u = ps.vb->b, off = ps.vbOff;
            } else if (uniforms[b.name].pass == passNo) {
                Buf *x = uniforms[b.name].b;
                x->lastUse = cur;
                u = x->b;
                off = uniforms[b.name].off;
            }
            if (b.vs >= 0) vertexBuffer(u, off, b.vs);
            if (b.fs >= 0) fragmentBuffer(u, off, b.fs);
        }
    }
    if (ps.vb) {
        ps.vb->lastUse = cur;
        vertexBuffer(ps.vb->b, ps.vbOff, VERTEX_SLOT);
    }
    for (int i = 1; i < MAX_VERTEX_BUFFERS; i++) {
        if (!p->strides[i] || !ps.more[i]) continue;
        ps.more[i]->lastUse = cur;
        void *v = (__bridge void *)ps.more[i]->b;
        Bound &o = es.vb[vertexSlot(i)];
        if (o.a == v && o.off == ps.moreOff[i]) continue;
        [enc setVertexBuffer:ps.more[i]->b offset:ps.moreOff[i] atIndex:vertexSlot(i)];
        o = {v, ps.moreOff[i]};
    }
    if (p->push && es.push != ps.pushNumber + 1) {
        es.push = ps.pushNumber + 1;
        [enc setVertexBytes:ps.push length:std::max(16, ps.pushLength) atIndex:PUSH_SLOT];
        [enc setFragmentBytes:ps.push length:std::max(16, ps.pushLength) atIndex:PUSH_SLOT];
    }
    if (!es.vb[DEFAULT_SLOT].a) {
        es.vb[DEFAULT_SLOT].a = (__bridge void *)zeroBuffer;
        [enc setVertexBuffer:zeroBuffer offset:0 atIndex:DEFAULT_SLOT];
    }
    ps.clean = true;
    ps.changes = 0;
    ps.drawnVb = ps.vb;
    ps.drawnOff = ps.vbOff;
    return true;
}

static id<MTLBuffer> fanIndices;
static int fanCount = 0;

static void draw(int first, int count, int instances, int firstInstance = 0) {
    if (count <= 0 || !prepare()) return;
    if (ps.pipe->mode == MODE_FAN) {
        if (count < 3) return;
        if (count > fanCount) {
            if (fanIndices) garbage.push_back({cur, K_MEMORY, nullptr, fanIndices, 0});
            fanCount = std::max(1024, count * 2);
            fanIndices = [dev newBufferWithLength:fanCount * 12 options:MTLResourceStorageModeShared];
            uint32_t *q = (uint32_t *)fanIndices.contents;
            for (int i = 0; i < fanCount - 2; i++) {
                *q++ = 0;
                *q++ = i + 1;
                *q++ = i + 2;
            }
        }
        [enc drawIndexedPrimitives:MTLPrimitiveTypeTriangle indexCount:(count - 2) * 3 indexType:MTLIndexTypeUInt32
                       indexBuffer:fanIndices indexBufferOffset:0 instanceCount:instances baseVertex:first baseInstance:firstInstance];
        return;
    }
    [enc drawPrimitives:(MTLPrimitiveType)ps.pipe->mode vertexStart:first vertexCount:count instanceCount:instances
          baseInstance:firstInstance];
}

static void drawIndexed(int baseVertex, int firstIndex, int count, int instances, int firstInstance = 0) {
    if (count <= 0 || !ps.ib || !ps.pipe) return;
    if (ps.pipe->mode == MODE_FAN) {
        // Minecraft's indices for fans just count up
        draw(baseVertex + firstIndex, count, instances, firstInstance);
        return;
    }
    if (!prepare()) return;
    ps.ib->lastUse = cur;
    int size = ps.ibType == MTLIndexTypeUInt32 ? 4 : 2;
    [enc drawIndexedPrimitives:(MTLPrimitiveType)ps.pipe->mode indexCount:count indexType:(MTLIndexType)ps.ibType
                   indexBuffer:ps.ib->b indexBufferOffset:(uint64_t)firstIndex * size
                 instanceCount:instances baseVertex:baseVertex baseInstance:firstInstance];
}

// The numbers of the draws are in a buffer
static void drawIndirect(Buf *b, uint64_t off, int draws, bool indexed) {
    if (draws <= 0 || (indexed && !ps.ib) || !prepare() || ps.pipe->mode == MODE_FAN) return;
    b->lastUse = cur;
    if (indexed) ps.ib->lastUse = cur;
    for (int i = 0; i < draws; i++) {
        if (indexed) {
            [enc drawIndexedPrimitives:(MTLPrimitiveType)ps.pipe->mode indexType:(MTLIndexType)ps.ibType indexBuffer:ps.ib->b
                     indexBufferOffset:0 indirectBuffer:b->b indirectBufferOffset:off + i * 20];
        } else {
            [enc drawPrimitives:(MTLPrimitiveType)ps.pipe->mode indirectBuffer:b->b indirectBufferOffset:off + i * 16];
        }
    }
}

// ---- copies

static void writeBuffer(Buf *dst, uint64_t dstOff, Buf *src, uint64_t srcOff, uint64_t len) {
    if (std::max(dst->lastUse, dst->lastUpload) <= completed.load(std::memory_order_acquire)) {
        memcpy(dst->p + dstOff, src->p + srcOff, len);  // the GPU is not using it: shared memory, no copy pass
        return;
    }
    if (dstOff == 0 && len == dst->size && !(dst->usage & 3)) {
        // Overwritten as a whole: new memory for the new content, the GPU keeps reading the old one
        id<MTLBuffer> b = takeMemory(dst->cap);
        if (b) {
            garbage.push_back({cur, K_MEMORY, nullptr, dst->b, dst->cap});
            dst->b = b;
            dst->p = (uint8_t *)b.contents;
            // The GPU may still read through these
            for (auto &x : dst->texel) garbage.push_back({cur, K_MEMORY, nullptr, nil, 0, x.second});
            dst->texel.clear();
            dst->lastUse = dst->lastUpload = 0;
            memcpy(dst->p, src->p + srcOff, len);
            return;
        }
    }
    id<MTLBlitCommandEncoder> e = uploadBlit(dst->lastUse);
#if TARGET_OS_OSX
    len = (len + 3) & ~3ull;  // Macs only copy whole words
#endif
    [e copyFromBuffer:src->b sourceOffset:srcOff toBuffer:dst->b destinationOffset:dstOff size:len];
    if (e == blit) dst->lastUse = cur;
    else dst->lastUpload = cur;
}

static void commitUploads() {
    if (!preBlit) return;
    [preBlit endEncoding];
    preBlit = nil;
    [cbPre commit];
    cbPre = nil;
}

static id<MTLCommandBuffer> cbEarly;  // the part of this frame that was sent off before the rest

static uint64_t nanos(id<MTLCommandBuffer> b) {
    if (b.error) {
        // In the background every frame fails, one line is enough
        static std::atomic<int> told{0};
        if (told++ < 5) LOG(@"frame: %@", b.error);
    }
    double t = b.GPUEndTime - b.GPUStartTime;
    return t > 0 ? (uint64_t)(t * 1e9) : 0;
}

// iOS hands out only as many pictures as the screen shows. Whoever asks for the next one too early waits, and the game with
// them. Without a limit (VSync off, or the switch in Crystall's settings) a picture that would have to wait is not shown.
[[maybe_unused]] static std::atomic<int> underway{0};  // given to the screen, not on it yet
static std::atomic<bool> vsyncOn{true};
static bool showsThis() {
#if TARGET_OS_IPHONE
    static int *app = (int *)dlsym(RTLD_DEFAULT, "CrystallFreeFPS");
    if (vsyncOn.load() && !(app && *app)) return true;
    static double shown;
    double now = CACurrentMediaTime();
    // iOS may forget to tell about a picture: never stand still because of that
    if (now - shown > 0.1) underway.store(0);
    if (underway.load() >= 2) return false;
    shown = now;
#endif
    return true;
}

static void willShow(id<CAMetalDrawable> drawable) {
#if TARGET_OS_IPHONE
    underway++;
    [drawable addPresentedHandler:^(id<MTLDrawable>) {
        int n = underway.load();
        while (n > 0 && !underway.compare_exchange_weak(n, n - 1)) {}
    }];
#endif
}

static void present(View *v) {
    flushClear(v->tex);
    // Minecraft clears the depth at the start of every frame: nobody needs it after the picture is done
    endRender(!(enc && es.depth && es.n == 1 && es.color[0] == v->tex && es.level == 0));
    endBlit();
    if (!layer || !showsThis()) return;
    // Getting the next picture of the screen can take a while. Then the graphics chip draws the frame meanwhile.
    static double waited = 0;
    if (cbMain && waited > 0.0003) {
        commitUploads();
        [cbMain commit];
        cbEarly = cbMain;
        cbMain = nil;
    }
    CGSize size = CGSizeMake(std::max(1, v->tex->w >> v->base), std::max(1, v->tex->h >> v->base));
    if (!CGSizeEqualToSize(layer.drawableSize, size)) layer.drawableSize = size;
    double before = CACurrentMediaTime();
    id<CAMetalDrawable> drawable = [layer nextDrawable];
    waited = CACurrentMediaTime() - before;
    if (!drawable) return;
    willShow(drawable);
    static id<MTLRenderPipelineState> pipe;
    if (!pipe) {
        MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
        d.vertexFunction = [builtins newFunctionWithName:@"cm_full"];
        d.fragmentFunction = [builtins newFunctionWithName:@"cm_present"];
        d.colorAttachments[0].pixelFormat = layer.pixelFormat;
        NSError *err = nil;
        pipe = [dev newRenderPipelineStateWithDescriptor:d error:&err];
        if (!pipe) LOG(@"present pipeline: %@", err);
    }
    MTLRenderPassDescriptor *d = [MTLRenderPassDescriptor renderPassDescriptor];
    d.colorAttachments[0].texture = drawable.texture;
    d.colorAttachments[0].loadAction = MTLLoadActionDontCare;
    d.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> e = [mainCommands() renderCommandEncoderWithDescriptor:d];
    float z[4] = {0, 0, 0, 0};
    [e setRenderPipelineState:pipe];
    [e setVertexBytes:z length:16 atIndex:0];
    [e setFragmentTexture:v->t atIndex:0];
    [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [e endEncoding];
    v->tex->lastUse = cur;
    [cbMain presentDrawable:drawable];
#if TARGET_OS_IPHONE
    // Crystall's loading screen goes away with the first picture of the game
    static bool shown;
    if (!shown) {
        shown = true;
        void (*first)(void) = (void (*)(void))dlsym(RTLD_DEFAULT, "CrystallLoadingFirstFrame");
        if (first) first();
    }
#endif
}

// ---- the world was drawn smaller (Upscale.java) and becomes as large as the screen

#if __has_include(<MetalFX/MetalFX.h>)
// MetalFX is Apple's own, on iOS 16 and macOS 13. The library also has to start where it does not exist, so it is
// looked for by name and never linked
static id<MTLFXSpatialScaler> scaler API_AVAILABLE(ios(16.0), macos(13.0));

static bool metalFX(View *from, View *to) {
    if (@available(iOS 16.0, macOS 13.0, *)) {
        static Class kind;
        static bool looked, broken;
        if (!looked) {
            looked = true;
            dlopen("/System/Library/Frameworks/MetalFX.framework/MetalFX", RTLD_LAZY);
            kind = NSClassFromString(@"MTLFXSpatialScalerDescriptor");
            if (kind && ![kind supportsDevice:dev]) kind = nil;
            LOG(@"MetalFX is %@", kind ? @"there" : @"not there");
        }
        if (!kind || broken) return false;
        id<MTLTexture> a = from->t, b = to->t;
        if (a.width > b.width || a.height > b.height) return false;
        if (!scaler || scaler.inputWidth != a.width || scaler.inputHeight != a.height || scaler.outputWidth != b.width || scaler.outputHeight != b.height) {
            // The old one may still be at work for a frame before this one
            if (scaler) garbage.push_back({cur, K_MEMORY, nullptr, (id<MTLBuffer>)(id)scaler, 0});
            MTLFXSpatialScalerDescriptor *d = [kind new];
            d.colorTextureFormat = a.pixelFormat;
            d.outputTextureFormat = b.pixelFormat;
            d.inputWidth = a.width;
            d.inputHeight = a.height;
            d.outputWidth = b.width;
            d.outputHeight = b.height;
            d.colorProcessingMode = MTLFXSpatialScalerColorProcessingModePerceptual;
            scaler = [d newSpatialScalerWithDevice:dev];
            if (!scaler || (scaler.colorTextureUsage & ~a.usage) || (scaler.outputTextureUsage & ~b.usage)) {
                LOG(@"MetalFX does not work with these pictures");
                scaler = nil;
                broken = true;
                return false;
            }
        }
        scaler.colorTexture = a;
        scaler.outputTexture = b;
        [scaler encodeToCommandBuffer:mainCommands()];
        return true;
    }
    return false;
}
#else
static bool metalFX(View *, View *) { return false; }
#endif

static void upscale(View *from, View *to) {
    flushClear(from->tex);
    endRender(false);  // the depth of the small picture is not looked at any more
    endBlit();
    from->tex->lastUse = to->tex->lastUse = cur;
    to->tex->clearPending = false;
    if (metalFX(from, to)) return;
    static std::map<MTLPixelFormat, id<MTLRenderPipelineState>> &pipes = *new std::map<MTLPixelFormat, id<MTLRenderPipelineState>>;
    __strong id<MTLRenderPipelineState> &pipe = pipes[to->tex->pf];
    if (!pipe) {
        MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
        d.vertexFunction = [builtins newFunctionWithName:@"cm_full"];
        d.fragmentFunction = [builtins newFunctionWithName:@"cm_larger"];
        d.colorAttachments[0].pixelFormat = to->tex->pf;
        NSError *err = nil;
        pipe = [dev newRenderPipelineStateWithDescriptor:d error:&err];
        if (!pipe) LOG(@"upscale pipeline: %@", err);
    }
    if (!pipe) return;
    MTLRenderPassDescriptor *d = [MTLRenderPassDescriptor renderPassDescriptor];
    d.colorAttachments[0].texture = to->t;
    d.colorAttachments[0].loadAction = MTLLoadActionDontCare;
    d.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> e = [mainCommands() renderCommandEncoderWithDescriptor:d];
    float z[4] = {0, 0, 0, 0};
    [e setRenderPipelineState:pipe];
    [e setVertexBytes:z length:16 atIndex:0];
    [e setFragmentTexture:from->t atIndex:0];
    [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [e endEncoding];
}

static void release(Garbage &g) {
    switch (g.kind) {
        case K_BUF: {
            Buf *b = (Buf *)g.ptr;
            giveMemory(b->b, b->cap);
            delete b;
            break;
        }
        case K_TEX: {
            Tex *t = (Tex *)g.ptr;
            if (--t->refs == 0) delete t;
            break;
        }
        case K_VIEW: {
            View *v = (View *)g.ptr;
            if (--v->tex->refs == 0) delete v->tex;
            delete v;
            break;
        }
        case K_SAMP: delete (Samp *)g.ptr; break;
        case K_PIPE:
            waitReady((Pipe *)g.ptr);
            delete (Pipe *)g.ptr;
            break;
        case K_MEMORY:
            if (g.cap) giveMemory(g.memory, g.cap);
            break;
    }
}

static void commit(uint64_t serial) {
    endRender();
    endBlit();
    if (timed) {
        stepNow = 0;
        if (++framesTimed % 200 == 0) {
            double all = 0;
            for (auto &s : steps) if (s.second.second > 60) all += s.second.first / 200;
            LOG(@"[Steps] a frame: %.2f ms", all);
            for (auto &s : steps) if (s.second.second > 60) LOG(@"[Steps] %6.3f ms in %3d of 200: %s", s.second.first / s.second.second, s.second.second, s.first.c_str());
            steps.clear();
        }
    }
    commitUploads();
    id<MTLCommandBuffer> c = mainCommands(), early = cbEarly;
    cbEarly = nil;
    [c addCompletedHandler:^(id<MTLCommandBuffer> b) {
        uint64_t t = nanos(b) + (early ? nanos(early) : 0);
        if (t) gpuNanos.store(t);
        markDone(serial);
    }];
    [c commit];
    cbMain = nil;
    cur = serial + 1;
    uint64_t done = completed.load();
    while (!garbage.empty() && garbage.front().serial <= done) {
        release(garbage.front());
        garbage.pop_front();
    }
}

struct Reader {
    const uint8_t *p;
    int i() {
        int v;
        memcpy(&v, p, 4);
        p += 4;
        return v;
    }
    uint64_t l() {
        uint64_t v;
        memcpy(&v, p, 8);
        p += 8;
        return v;
    }
    double d() {
        double v;
        memcpy(&v, p, 8);
        p += 8;
        return v;
    }
    float f() {
        float v;
        memcpy(&v, p, 4);
        p += 4;
        return v;
    }
    template <class T> T *o() { return (T *)l(); }
};

static void beginPass(View *d, int n) {
    passNo++;
    ps = {};
    ps.n = n;
    ps.depth = d;
    ps.texDirty = true;
}

static void setClear(Tex *t, uint32_t argb, double depth) {
    if (t->depth) {
        t->cd = (float)depth;
    } else {
        t->cc[0] = (argb >> 16 & 255) / 255.f;
        t->cc[1] = (argb >> 8 & 255) / 255.f;
        t->cc[2] = (argb & 255) / 255.f;
        t->cc[3] = (argb >> 24) / 255.f;
    }
    t->clearPending = true;
}

// A compute shader with the textures and uniforms of this pass
static void dispatch(int x, int y, int z) {
    Pipe *p = ps.pipe;
    if (!p || !p->compute || !waitReady(p) || x <= 0 || y <= 0 || z <= 0) return;
    for (auto &b : p->binds) {
        if (!b.tex) continue;
        View *v = textures[b.name].pass == passNo ? textures[b.name].v : nullptr;
        if (v) flushClear(v->tex);
        else if (b.kind == cm::Texture::IMAGE) return;
    }
    endRender();
    endBlit();
    id<MTLComputeCommandEncoder> c = [mainCommands() computeCommandEncoder];
    [c setComputePipelineState:p->kernel];
    for (auto &b : p->binds) {
        if (b.tex) {
            View *v = textures[b.name].pass == passNo ? textures[b.name].v : nullptr;
            Samp *s = v ? textures[b.name].s : nullptr;
            if (v) v->tex->lastUse = cur;
            [c setTexture:v ? v->t : b.kind == cm::Texture::CUBE ? dummyCube : b.kind == cm::Texture::VOLUME ? dummyVolume
                        : b.kind == cm::Texture::DEPTH ? dummyDepth : dummyTexture atIndex:b.fs];
            if (b.fsSampler >= 0) [c setSamplerState:s ? s->s : dummySampler atIndex:b.fsSampler];
        } else if (uniforms[b.name].pass == passNo) {
            uniforms[b.name].b->lastUse = cur;
            [c setBuffer:uniforms[b.name].b->b offset:uniforms[b.name].off atIndex:b.fs];
        } else {
            [c setBuffer:zeroBuffer offset:0 atIndex:b.fs];
        }
    }
    [c dispatchThreadgroups:MTLSizeMake(x, y, z) threadsPerThreadgroup:MTLSizeMake(p->local[0], p->local[1], p->local[2])];
    [c endEncoding];
}

static void run(const uint8_t *data, size_t len) {
    Reader r = {data};
    const uint8_t *end = data + len;
    while (r.p < end) {
        int op = r.i(), a = r.i();
        if (op != OP_DRAWI && op != OP_UNIFORM && op != OP_VB && op != OP_IB && op != OP_DRAW && op != OP_DRAWI_FULL &&
            !(op == OP_VERTICES_AT && a == 0)) ps.clean = false;
        switch (op) {
            case OP_BEGIN: {
                View *c = r.o<View>(), *d = r.o<View>();
                uint32_t argb = r.i();
                r.i();
                double z = r.d();
                beginPass(d, 1);
                ps.color[0] = c;
                if (c->none) {
                    ps.n = 0;
                    ps.depth = nullptr;
                    break;
                }
                if (a & 1) {
                    // Only a whole texture can be cleared later; a single mip level is cleared now
                    if (c->base == 0) setClear(c->tex, argb, 0);
                    else {
                        Tex *t = c->tex;
                        beginRender(&t, 1, c->base, nullptr);
                        float col[4] = {(argb >> 16 & 255) / 255.f, (argb >> 8 & 255) / 255.f, (argb & 255) / 255.f, (argb >> 24) / 255.f};
                        clearQuad(col, nullptr, 0, 0, es.w, es.h);
                    }
                }
                if ((a & 2) && d) setClear(d->tex, 0, z);
                break;
            }
            case OP_BEGIN_MULTI: {
                View *d = r.o<View>();
                int n = a & 255;
                beginPass(d, n);
                ps.whole = a >> 8 & 255;
                ps.wholeOne = a >> 16 & 255;
                for (int i = 0; i < n; i++) ps.color[i] = r.o<View>();
                break;
            }
            case OP_MIPS: {
                Tex *t = r.o<Tex>();
                flushClear(t);
                if (t->mips > 1) [mainBlit() generateMipmapsForTexture:t->t];
                t->lastUse = cur;
                break;
            }
            case OP_DISPATCH: {
                int x = r.i(), y = r.i(), z = r.i();
                r.i();
                dispatch(x, y, z);
                break;
            }
            case OP_CLEAR_FLOAT: {
                Tex *t = r.o<Tex>();
                for (int i = 0; i < 4; i++) t->cc[i] = r.f();
                t->clearPending = true;
                break;
            }
            case OP_END:
                ps.n = 0;
                ps.depth = nullptr;
                break;
            case OP_PIPELINE:
                ps.pipe = r.o<Pipe>();
                ps.texDirty = true;
                break;
            case OP_UNIFORM: {
                uniforms[a].b = r.o<Buf>();
                uniforms[a].off = r.l();
                uniforms[a].pass = passNo;
                if (ps.changes < 8) ps.changed[ps.changes++] = a;
                else ps.clean = false;
                break;
            }
            case OP_TEXTURE:
                textures[a].v = r.o<View>();
                textures[a].s = r.o<Samp>();
                textures[a].pass = passNo;
                ps.texDirty = true;
                break;
            case OP_SCISSOR:
                ps.scissor = a;
                ps.sx = r.i();
                ps.sy = r.i();
                ps.sw = r.i();
                ps.sh = r.i();
                break;
            case OP_VB:
                ps.vb = r.o<Buf>();
                ps.vbOff = 0;
                break;
            case OP_BEGIN_PASS: {
                View *d = r.o<View>();
                bool clearDepth = r.i(), keep = r.i();
                double z = r.d();
                if (keep) {
                    // The next step of a pass: other pictures, but everything bound stays
                    for (View *&c : ps.color) c = nullptr;
                    ps.n = a;
                    ps.depth = d;
                    ps.texDirty = true;
                } else {
                    beginPass(d, a);
                }
                ps.ax = r.i();
                ps.ay = r.i();
                ps.aw = r.i();
                ps.ah = r.i();
                bool none = false;
                View *first = d;
                auto part = [&](View *v) { return ps.ax > 0 || ps.ay > 0 || ps.aw < v->tex->w >> v->base || ps.ah < v->tex->h >> v->base; };
                for (int i = 0; i < a; i++) {
                    View *c = ps.color[i] = r.o<View>();
                    bool clear = r.i();
                    r.i();
                    float col[4];
                    for (float &x : col) x = r.f();
                    if (!c) continue;
                    none = none || c->none;
                    first = c;
                    if (!clear || c->none) continue;
                    if (part(c)) {
                        // Only this part: the picture of all item icons gets a new one this way (Minecraft 26.4)
                        Tex *t = c->tex;
                        bool deep = clearDepth && d && !d->none;
                        beginRender(&t, 1, c->base, d ? d->tex : nullptr);
                        float zf = (float)z;
                        clearQuad(col, deep ? &zf : nullptr, ps.ax, ps.ay, ps.aw, ps.ah);
                        if (deep) clearDepth = false;
                    } else if (c->base == 0) {
                        memcpy(c->tex->cc, col, 16);
                        c->tex->clearPending = true;
                    } else {
                        Tex *t = c->tex;
                        beginRender(&t, 1, c->base, nullptr);
                        clearQuad(col, nullptr, 0, 0, es.w, es.h);
                    }
                }
                if (none || !first) {
                    ps.n = 0;
                    ps.depth = nullptr;
                    break;
                }
                if (clearDepth && d && part(d)) {
                    float zf = (float)z;
                    beginRender(nullptr, 0, 0, d->tex);
                    clearQuad(nullptr, &zf, ps.ax, ps.ay, ps.aw, ps.ah);
                } else if (clearDepth && d) {
                    setClear(d->tex, 0, z);
                }
                ps.area = part(first);
                break;
            }
            case OP_VERTICES_AT: {
                Buf *b = r.o<Buf>();
                uint64_t off = r.l();
                if (a == 0) {
                    ps.vb = b;
                    ps.vbOff = off;
                } else if (a < MAX_VERTEX_BUFFERS) {
                    ps.more[a] = b;
                    ps.moreOff[a] = off;
                }
                break;
            }
            case OP_DRAWI_FULL: {
                int first = r.i(), count = r.i(), base = r.i(), firstInstance = r.i();
                if (a <= 0) break;
                // Pieces of the world share one big buffer. Drawn one by one with the number of their first vertex, some came out
                // with the vertices of another piece in the tests, although the numbers and the memory were right (cause unknown).
                // So the buffer is set to where the piece starts.
                if (base > 0 && ps.pipe && ps.vb && ps.pipe->mode != MODE_FAN && ps.pipe->stride > 0 &&
                    ps.pipe->stride % 4 == 0 && !ps.pipe->steps[0]) {
                    uint64_t before = ps.vbOff;
                    ps.vbOff += (uint64_t)base * ps.pipe->stride;
                    drawIndexed(0, first, count, a, firstInstance);
                    ps.vbOff = before;
                } else {
                    drawIndexed(base, first, count, a, firstInstance);
                }
                break;
            }
            case OP_DRAW_FULL: {
                int first = r.i(), count = r.i(), firstInstance = r.i();
                r.i();
                if (a > 0) draw(first, count, a, firstInstance);
                break;
            }
            case OP_DRAWI_INDIRECT:
            case OP_DRAW_INDIRECT: {
                Buf *b = r.o<Buf>();
                uint64_t off = r.l();
                drawIndirect(b, off, a, op == OP_DRAWI_INDIRECT);
                break;
            }
            case OP_PUSH:
                memcpy(ps.push, r.p, std::min(a, 256));
                r.p += (a + 7) & ~7;
                ps.pushLength = std::min((a + 15) & ~15, 256);
                ps.pushNumber++;
                break;
            case OP_CLEAR_AREA: {
                Tex *c = r.o<Tex>(), *d = r.o<Tex>();
                float col[4];
                for (float &x : col) x = r.f();
                float z = (float)r.d();
                int x = r.i(), y = r.i(), w = r.i(), h = r.i();
                if (c && (enc == nil || es.n != 1 || es.color[0] != c || es.depth != d || es.level || c->clearPending || (d && d->clearPending)))
                    beginRender(&c, 1, 0, d);
                if (c) clearQuad(col, d ? &z : nullptr, x, y, w, h);
                break;
            }
            case OP_VIEWPORT:
                for (int &x : ps.view) x = r.i();
                break;
            case OP_IB:
                ps.ib = r.o<Buf>();
                ps.ibType = a;
                break;
            case OP_DRAWI: {
                int base = r.i(), first = r.i(), count = r.i();
                r.i();
                drawIndexed(base, first, count, std::max(1, a));
                break;
            }
            case OP_DRAW: {
                int first = r.i(), count = r.i();
                draw(first, count, std::max(1, a));
                break;
            }
            case OP_CLEAR: {
                Tex *c = r.o<Tex>(), *d = r.o<Tex>();
                uint32_t argb = r.i();
                r.i();
                double z = r.d();
                int x = r.i(), y = r.i(), w = r.i(), h = r.i();
                if (!(a & 4)) {
                    if (c) setClear(c, argb, 0);
                    if (d) setClear(d, 0, z);
                    break;
                }
                if (!c && !d) break;
                if (!(enc && es.n == (c ? 1 : 0) && es.color[0] == c && es.depth == d && es.level == 0) || (c && c->clearPending) || (d && d->clearPending)) {
                    beginRender(&c, c ? 1 : 0, 0, d);
                }
                float col[4] = {(argb >> 16 & 255) / 255.f, (argb >> 8 & 255) / 255.f, (argb & 255) / 255.f, (argb >> 24) / 255.f};
                float zf = (float)z;
                clearQuad(c ? col : nullptr, d ? &zf : nullptr, x, y, w, h);
                break;
            }
            case OP_WRITE_BUF: {
                Buf *dst = r.o<Buf>();
                uint64_t dstOff = r.l();
                Buf *src = r.o<Buf>();
                uint64_t srcOff = r.l(), n = r.l();
                writeBuffer(dst, dstOff, src, srcOff, n);
                break;
            }
            case OP_COPY_BUF: {
                Buf *dst = r.o<Buf>();
                uint64_t dstOff = r.l();
                Buf *src = r.o<Buf>();
                uint64_t srcOff = r.l(), n = r.l();
                [mainBlit() copyFromBuffer:src->b sourceOffset:srcOff toBuffer:dst->b destinationOffset:dstOff size:n];
                src->lastUse = dst->lastUse = cur;
                break;
            }
            case OP_WRITE_TEX: {
                Tex *t = r.o<Tex>();
                Buf *src = r.o<Buf>();
                uint64_t off = r.l();
                int x = r.i(), y = r.i(), w = r.i(), h = r.i();
                uint64_t row = r.l();
                if (w <= 0 || h <= 0 || (a & 255) >= t->mips) break;
                flushClear(t);
                id<MTLBlitCommandEncoder> e = uploadBlit(t->lastUse);
                int deep = t->t.textureType == MTLTextureType3D ? t->layers : 1;  // always all of it
                [e copyFromBuffer:src->b sourceOffset:off sourceBytesPerRow:row sourceBytesPerImage:row * h
                       sourceSize:MTLSizeMake(w, h, deep) toTexture:t->t destinationSlice:(a >> 8) destinationLevel:(a & 255)
                destinationOrigin:MTLOriginMake(x, y, 0)];
                if (e == blit) t->lastUse = cur;
                break;
            }
            case OP_TEX_TO_BUF: {
                Tex *t = r.o<Tex>();
                Buf *dst = r.o<Buf>();
                uint64_t off = r.l();
                int x = r.i(), y = r.i(), w = r.i(), h = r.i();
                if (w <= 0 || h <= 0 || a >= t->mips) break;
                flushClear(t);
                [mainBlit() copyFromTexture:t->t sourceSlice:0 sourceLevel:a sourceOrigin:MTLOriginMake(x, y, 0)
                                 sourceSize:MTLSizeMake(w, h, 1) toBuffer:dst->b destinationOffset:off
                     destinationBytesPerRow:w * t->bpp destinationBytesPerImage:w * h * t->bpp];
                t->lastUse = dst->lastUse = cur;
                break;
            }
            case OP_TEX_TO_TEX: {
                Tex *src = r.o<Tex>(), *dst = r.o<Tex>();
                int dx = r.i(), dy = r.i(), sx = r.i(), sy = r.i(), w = r.i(), h = r.i();
                if (w <= 0 || h <= 0 || a >= src->mips || a >= dst->mips) break;
                flushClear(src);
                if (dx == 0 && dy == 0 && w == dst->w && h == dst->h && a == 0) dst->clearPending = false;
                flushClear(dst);
                [mainBlit() copyFromTexture:src->t sourceSlice:0 sourceLevel:a sourceOrigin:MTLOriginMake(sx, sy, 0)
                                 sourceSize:MTLSizeMake(w, h, 1) toTexture:dst->t destinationSlice:0 destinationLevel:a
                          destinationOrigin:MTLOriginMake(dx, dy, 0)];
                src->lastUse = dst->lastUse = cur;
                break;
            }
            case OP_UPSCALE: {
                View *from = r.o<View>();
                upscale(from, r.o<View>());
                break;
            }
            case OP_PRESENT: present(r.o<View>()); break;
            case OP_DELETE: garbage.push_back({cur, a, r.o<void>(), nil, 0}); break;
            case OP_COMMIT: commit(r.l()); break;
            default: LOG(@"unknown command %d", op); return;
        }
    }
}

// ---------------------------------------------------------------- handing commands over

struct Block {
    uint8_t *p;
    size_t len;
};
static const size_t BLOCK_SIZE = 256 << 10;
static std::mutex &subLock = *new std::mutex;
static std::condition_variable &subCond = *new std::condition_variable;
static std::deque<Block> &subs = *new std::deque<Block>;
static std::vector<uint8_t *> &freeBlocks = *new std::vector<uint8_t *>;

static void *drawingThread(void *) {
    pthread_setname_np("Crystall Metal");
    pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
    for (;;) {
        Block b;
        {
            std::unique_lock<std::mutex> g(subLock);
            subCond.wait(g, [] { return !subs.empty(); });
            b = subs.front();
            subs.pop_front();
        }
        @autoreleasepool {
            run(b.p, b.len);
        }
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

// ---------------------------------------------------------------- start

static NSString *const BUILTIN_SOURCE = @"#include <metal_stdlib>\n"
"using namespace metal;\n"
"struct V { float4 p [[position]]; float2 uv; };\n"
"vertex V cm_full(uint i [[vertex_id]], constant float4 &d [[buffer(0)]]) {\n"
"    float2 q = float2((i << 1) & 2, i & 2);\n"
"    return { float4(q * 2 - 1, d.x, 1), q };\n"
"}\n"
"fragment float4 cm_clear(constant float4 &c [[buffer(0)]]) { return c; }\n"
"fragment float4 cm_present(V in [[stage_in]], texture2d<float> t [[texture(0)]]) {\n"
"    constexpr sampler s(filter::linear);\n"
"    return float4(t.sample(s, in.uv).rgb, 1);\n"
"}\n"
// Catmull-Rom with five looks at the picture instead of sixteen, kept between the neighbours (as in Upscale.java)
"fragment float4 cm_larger(V in [[stage_in]], texture2d<float> t [[texture(0)]]) {\n"
"    constexpr sampler s(filter::linear, address::clamp_to_edge);\n"
"    float2 size = float2(t.get_width(), t.get_height()), one = 1 / size, at = in.uv * size, mid = floor(at - .5) + .5, f = at - mid;\n"
"    float2 w0 = f * (-.5 + f * (1 - .5 * f)), w1 = 1 + f * f * (-2.5 + 1.5 * f), w2 = f * (.5 + f * (2 - 1.5 * f)), w3 = f * f * (-.5 + .5 * f), w12 = w1 + w2;\n"
"    float2 p0 = (mid - 1) * one, p3 = (mid + 2) * one, p12 = (mid + w2 / w12) * one;\n"
"    float a = w12.x * w12.y, b = w12.x * w0.y, d = w12.x * w3.y, e = w0.x * w12.y, g = w3.x * w12.y;\n"
"    float3 sum = (t.sample(s, p12).rgb * a + t.sample(s, float2(p12.x, p0.y)).rgb * b + t.sample(s, float2(p12.x, p3.y)).rgb * d\n"
"        + t.sample(s, float2(p0.x, p12.y)).rgb * e + t.sample(s, float2(p3.x, p12.y)).rgb * g) / (a + b + d + e + g);\n"
"    float3 n0 = t.sample(s, mid * one).rgb, n1 = t.sample(s, (mid + float2(1, 0)) * one).rgb;\n"
"    float3 n2 = t.sample(s, (mid + float2(0, 1)) * one).rgb, n3 = t.sample(s, (mid + 1) * one).rgb;\n"
"    return float4(clamp(sum, min(min(n0, n1), min(n2, n3)), max(max(n0, n1), max(n2, n3))), 1);\n"
"}\n";

#if TARGET_OS_OSX
// The test Macs write no crash report, so a test says itself where it ended
static void ended(int sig) {
    void *at[48];
    int n = backtrace(at, 48);
    static const char head[] = "[Crystall Metal] ended by a signal at\n";
    write(2, head, sizeof(head) - 1);
    backtrace_symbols_fd(at, n, 2);
    signal(sig, SIG_DFL);
    raise(sig);
}
#endif

static bool start() {
#if TARGET_OS_OSX
    if (getenv("MTL_DEBUG_LAYER")) signal(SIGABRT, ended);
#endif
    dev = MTLCreateSystemDefaultDevice();
    if (!dev) return false;
    MTLStorageMode written = MTLStorageModeShared; // textures filled from here
#if TARGET_OS_OSX
    if (!dev.hasUnifiedMemory) written = MTLStorageModeManaged; // Intel Macs, where the tests run
#endif
    queue = [dev newCommandQueueWithMaxCommandBufferCount:64];
    NSError *err = nil;
    builtins = [dev newLibraryWithSource:BUILTIN_SOURCE options:nil error:&err];
    if (!builtins) {
        LOG(@"built-in shaders: %@", err);
        return false;
    }
    zeroBuffer = [dev newBufferWithLength:65536 options:MTLResourceStorageModeShared];
    memset(zeroBuffer.contents, 0, 65536);
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:1 height:1 mipmapped:NO];
    d.storageMode = written;
    dummyTexture = [dev newTextureWithDescriptor:d];
    uint32_t white = 0xffffffff;
    [dummyTexture replaceRegion:MTLRegionMake2D(0, 0, 1, 1) mipmapLevel:0 withBytes:&white bytesPerRow:4];
    MTLTextureDescriptor *c = [MTLTextureDescriptor textureCubeDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm size:1 mipmapped:NO];
    c.storageMode = written;
    dummyCube = [dev newTextureWithDescriptor:c];
    MTLTextureDescriptor *v = [MTLTextureDescriptor new];
    v.textureType = MTLTextureType3D;
    v.pixelFormat = MTLPixelFormatRGBA8Unorm;
    v.storageMode = written;
    dummyVolume = [dev newTextureWithDescriptor:v];
    MTLTextureDescriptor *z = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatDepth32Float width:1 height:1 mipmapped:NO];
    z.storageMode = MTLStorageModePrivate;
    dummyDepth = [dev newTextureWithDescriptor:z];
    vertexName = nameId("CmVertices");
    dummySampler = [dev newSamplerStateWithDescriptor:[MTLSamplerDescriptor new]];
    openCache();
    compileQueue = [NSOperationQueue new];
    compileQueue.maxConcurrentOperationCount = std::max(2, (int)NSProcessInfo.processInfo.activeProcessorCount - 1);
    compileQueue.qualityOfService = NSQualityOfServiceUserInitiated;
    pthread_t t;
    pthread_create(&t, nullptr, drawingThread, nullptr);
    pthread_detach(t);
    return true;
}

static void attachLayer(void *surface) {
    if (!surface && TARGET_OS_IPHONE) return;
    layer = nil;
#if TARGET_OS_OSX
    bool ready = surface && [(__bridge id)surface isKindOfClass:CAMetalLayer.class];
    layer = ready ? (__bridge CAMetalLayer *)surface : [CAMetalLayer layer];
    layer.displaySyncEnabled = NO;
    // Without this the wide colors of newer Macs make everything too colorful
    CGColorSpaceRef colors = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    layer.colorspace = colors;
    CGColorSpaceRelease(colors);
    if (surface && !ready) {
        NSWindow *w = (__bridge NSWindow *)surface;
        void (^attach)(void) = ^{
            // In this order the view uses this layer instead of managing one of its own
            w.contentView.layer = layer;
            w.contentView.wantsLayer = YES;
        };
        if (NSThread.isMainThread) attach();
        else dispatch_sync(dispatch_get_main_queue(), attach);
    }
#else
    CALayer *l = (__bridge CALayer *)surface;
    if ([l isKindOfClass:CAMetalLayer.class]) layer = (CAMetalLayer *)l;
#endif
    if (!layer) {
        LOG(@"no Metal layer to draw on");
        return;
    }
    layer.device = dev;
    layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    layer.framebufferOnly = YES;
    layer.opaque = YES;
    layer.maximumDrawableCount = 3;
}

// ---------------------------------------------------------------- Java

static std::string str(JNIEnv *env, jstring s) {
    if (!s) return "";
    const char *c = env->GetStringUTFChars(s, nullptr);
    std::string r = c;
    env->ReleaseStringUTFChars(s, c);
    return r;
}

JFN(jstring, init)(JNIEnv *env, jclass, jlong surface) {
    @autoreleasepool {
        static bool ok = start();
        if (!ok) return nullptr;
#if TARGET_OS_IPHONE
        // The game's thread belongs on the fast cores (Crystall does the same for OpenGL)
        pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
#endif
        attachLayer((void *)surface);
        return env->NewStringUTF(dev.name.UTF8String);
    }
}

JFN(jint, limit)(JNIEnv *, jclass, jint what) {
    if (what == 2) return TARGET_OS_IPHONE;
    if (what == 0) return [dev supportsFamily:MTLGPUFamilyApple3] || [dev supportsFamily:MTLGPUFamilyMac2] ? 16384 : 8192;
#if TARGET_OS_OSX
    return 256;
#else
    return 16;
#endif
}

JFN(jint, name)(JNIEnv *env, jclass, jstring s) { return nameId(str(env, s)); }

JFN(jlong, newBuffer)(JNIEnv *, jclass, jlong size, jint usage) {
    @autoreleasepool {
        return (jlong)newBuf(size, usage);
    }
}

JFN(jlong, contents)(JNIEnv *, jclass, jlong b) { return (jlong)((Buf *)b)->p; }

JFN(jlong, newTexture)(JNIEnv *env, jclass, jint format, jint w, jint h, jint layers, jint mips, jint usage, jstring label) {
    @autoreleasepool {
        MTLTextureDescriptor *d = [MTLTextureDescriptor new];
        // Bits Minecraft does not use: 32 a volume with "layers" as its depth, 64 compute shaders write into it
        d.textureType = (usage & 16) ? MTLTextureTypeCube : (usage & 32) ? MTLTextureType3D : MTLTextureType2D;
        if (usage & 32) d.depth = layers;
        d.pixelFormat = (MTLPixelFormat)format;
        d.width = w;
        d.height = h;
        // OpenGL takes more levels than the size allows (16x16 with 6), Metal does not. The extra ones have no pixels.
        int most = 1;
        while (std::max(w, h) >> most) most++;
        mips = std::min(mips, most);
        d.mipmapLevelCount = mips;
        d.storageMode = MTLStorageModePrivate;
        d.usage = MTLTextureUsageShaderRead | ((usage & 8) ? MTLTextureUsageRenderTarget : 0) | ((usage & 64) ? MTLTextureUsageShaderWrite : 0);
        id<MTLTexture> t = [dev newTextureWithDescriptor:d];
        if (!t) return 0;
        t.label = [NSString stringWithUTF8String:str(env, label).c_str()];
        Tex *o = new Tex();
        o->t = t;
        o->pf = d.pixelFormat;
        o->w = w;
        o->h = h;
        o->layers = layers;
        o->mips = mips;
        o->depth = d.pixelFormat == MTLPixelFormatDepth32Float || format == 260 || format == 250;
        o->bpp = pixelSize(format);
        // New memory can hold anything: start with nothing in it, as drivers do for OpenGL
        if (usage & 8) {
            o->clearPending = true;
            o->cd = 1;
        }
        return (jlong)o;
    }
}

JFN(jlong, newView)(JNIEnv *, jclass, jlong tex, jint base, jint levels) {
    @autoreleasepool {
        Tex *t = (Tex *)tex;
        View *v = new View();
        v->tex = t;
        v->none = base >= t->mips;
        base = std::min(base, t->mips - 1);
        levels = std::min(levels, t->mips - base);
        v->base = base;
        v->levels = levels;
        v->t = base == 0 && levels == t->mips
            ? t->t
            : [t->t newTextureViewWithPixelFormat:t->pf textureType:t->t.textureType levels:NSMakeRange(base, levels)
                                           slices:NSMakeRange(0, t->t.textureType == MTLTextureTypeCube ? 6 : 1)];
        t->refs++;
        return (jlong)v;
    }
}

JFN(jlong, newSampler)(JNIEnv *, jclass, jboolean clampU, jboolean clampV, jboolean linearMin, jboolean linearMag, jint aniso, jfloat maxLod,
                       jboolean compare) {
    @autoreleasepool {
        MTLSamplerDescriptor *d = [MTLSamplerDescriptor new];
        d.sAddressMode = clampU ? MTLSamplerAddressModeClampToEdge : MTLSamplerAddressModeRepeat;
        d.tAddressMode = clampV ? MTLSamplerAddressModeClampToEdge : MTLSamplerAddressModeRepeat;
        d.rAddressMode = d.sAddressMode;
        d.minFilter = linearMin ? MTLSamplerMinMagFilterLinear : MTLSamplerMinMagFilterNearest;
        d.magFilter = linearMag ? MTLSamplerMinMagFilterLinear : MTLSamplerMinMagFilterNearest;
        d.mipFilter = MTLSamplerMipFilterLinear;
        d.maxAnisotropy = std::min(16, std::max(1, (int)aniso));
        if (maxLod >= 0) d.lodMaxClamp = maxLod;
        if (compare) d.compareFunction = MTLCompareFunctionLessEqual;
        Samp *s = new Samp();
        s->s = [dev newSamplerStateWithDescriptor:d];
        return (jlong)s;
    }
}

// state: mode, cull, wireframe, depth test, compare, depth write, logic op, wants depth, stride
// targets: for every color attachment its write mask, whether it blends, srcRGB, dstRGB, srcA, dstA
// formats: of the attachments, or empty for Minecraft's single RGBA8
JFN(jlong, newPipeline)(JNIEnv *env, jclass, jstring label, jstring vs, jstring fs, jintArray state, jfloat biasConst, jfloat biasSlope,
                        jobjectArray attrNames, jintArray attrInfo, jobjectArray texelNames, jintArray texelFormats,
                        jintArray targets, jintArray formats) {
    @autoreleasepool {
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
        jint *info = env->GetIntArrayElements(attrInfo, nullptr);
        for (int i = 0; i < env->GetArrayLength(attrNames); i++) {
            p->attrs.push_back({str(env, (jstring)env->GetObjectArrayElement(attrNames, i)), info[i * 2], info[i * 2 + 1]});
        }
        env->ReleaseIntArrayElements(attrInfo, info, JNI_ABORT);
        jint *tf = env->GetIntArrayElements(texelFormats, nullptr);
        for (int i = 0; i < env->GetArrayLength(texelNames); i++) {
            p->texelFormats[str(env, (jstring)env->GetObjectArrayElement(texelNames, i))] = tf[i];
        }
        env->ReleaseIntArrayElements(texelFormats, tf, JNI_ABORT);
        [compileQueue addOperationWithBlock:^{ compilePipe(p); }];
        return (jlong)p;
    }
}

// A compute shader; it is used and thrown away like the others
JFN(jlong, newCompute)(JNIEnv *env, jclass, jstring label, jstring source) {
    @autoreleasepool {
        Pipe *p = new Pipe();
        p->label = str(env, label);
        p->vs = str(env, source);
        p->compute = true;
        [compileQueue addOperationWithBlock:^{ compileCompute(p); }];
        return (jlong)p;
    }
}

static std::vector<uint32_t> words(JNIEnv *env, jbyteArray a) {
    std::vector<uint32_t> r;
    if (!a) return r;
    r.resize(env->GetArrayLength(a) / 4);
    env->GetByteArrayRegion(a, 0, (jsize)r.size() * 4, (jbyte *)r.data());
    return r;
}

static std::vector<std::string> strings(JNIEnv *env, jobjectArray a) {
    std::vector<std::string> r;
    for (int i = 0; i < env->GetArrayLength(a); i++) {
        jstring s = (jstring)env->GetObjectArrayElement(a, i);
        r.push_back(str(env, s));
        env->DeleteLocalRef(s);
    }
    return r;
}

// For Minecraft 26.2 and later. The shaders are GLSL (vs, fs) or SPIR-V (vb, fb, connected by number).
// state: mode, cull, wireframe, depth test, compare, depth write, wants depth, and maybe: turn the depth round
// attributes: format, offset, buffer, location; buffers: stride, step rate
// targets: write mask, blend, srcRGB, dstRGB, srcA, dstA, opRGB, opA
JFN(jlong, newPipelineFull)(JNIEnv *env, jclass, jstring label, jstring vs, jstring fs, jbyteArray vb, jbyteArray fb, jintArray state,
                            jfloat biasConst, jfloat biasSlope, jobjectArray attrNames, jintArray attrInfo, jintArray buffers,
                            jobjectArray bindings, jintArray texelFormats, jintArray targets, jintArray formats) {
    @autoreleasepool {
        Pipe *p = new Pipe();
        p->label = str(env, label);
        p->vs = str(env, vs);
        p->fs = str(env, fs);
        p->opt.zeroToOne = true;
        p->opt.spirv[0] = words(env, vb);
        p->opt.spirv[1] = words(env, fb);
        p->opt.bindings = strings(env, bindings);
        jint s[8] = {0};
        env->GetIntArrayRegion(state, 0, std::min<jsize>(8, env->GetArrayLength(state)), s);
        p->opt.mirrored = s[7];
        p->mode = s[0];
        p->cull = s[1];
        p->wire = s[2];
        p->depthTest = s[3];
        p->compare = s[4];
        p->depthWrite = s[5];
        p->logic = 0;
        p->wantsDepth = s[6];
        p->biasConst = biasConst;
        p->biasSlope = biasSlope;
        std::vector<jint> v(env->GetArrayLength(buffers));
        env->GetIntArrayRegion(buffers, 0, (jsize)v.size(), v.data());
        for (int i = 0; i < MAX_VERTEX_BUFFERS && i * 2 + 1 < (int)v.size(); i++) {
            p->strides[i] = v[i * 2];
            p->steps[i] = v[i * 2 + 1];
        }
        p->stride = p->strides[0];
        std::vector<std::string> names = strings(env, attrNames);
        v.resize(names.size() * 4);
        env->GetIntArrayRegion(attrInfo, 0, (jsize)v.size(), v.data());
        for (size_t i = 0; i < names.size(); i++) p->attrs.push_back({names[i], v[i * 4], v[i * 4 + 1], v[i * 4 + 2], v[i * 4 + 3]});
        v.resize(p->opt.bindings.size());
        env->GetIntArrayRegion(texelFormats, 0, (jsize)v.size(), v.data());
        for (size_t i = 0; i < v.size(); i++) {
            if (v[i]) p->texelFormats[p->opt.bindings[i]] = v[i];
        }
        p->targets.resize(env->GetArrayLength(targets) / 8);
        for (size_t i = 0; i < p->targets.size(); i++) env->GetIntArrayRegion(targets, (jsize)i * 8, 8, (jint *)&p->targets[i]);
        p->formats.resize(env->GetArrayLength(formats));
        env->GetIntArrayRegion(formats, 0, (jsize)p->formats.size(), (jint *)p->formats.data());
        [compileQueue addOperationWithBlock:^{ compilePipe(p); }];
        return (jlong)p;
    }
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

JFN(jlong, gpuTime)(JNIEnv *, jclass) { return (jlong)gpuNanos.load(); }

JFN(void, vsync)(JNIEnv *, jclass, jboolean on) {
    vsyncOn.store(on);
#if TARGET_OS_OSX
    layer.displaySyncEnabled = on;
#endif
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
