// Crystall Metal: draws Minecraft directly with Metal, without OpenGL in between.
//
// How it works: the game thread only writes small commands into memory (see Recorder.java). A second
// thread, below, reads them and does the actual Metal work, so the game never waits for the driver.
//
// Coordinates: everything is kept the way OpenGL does it. The vertex shaders flip y, so row 0 of every
// render target is the bottom of the picture, as Minecraft expects; only presenting turns it around.
//
// Copyright (C) 2026 Nichtpino1. GPL-3.0-or-later, see LICENSE in the repository.

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#include <dlfcn.h>
#include <TargetConditionals.h>
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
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
static const int MODE_FAN = 100;     // Metal has no triangle fans
static const int MAX_COLORS = 8;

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
    std::map<int, id<MTLTexture>> texel;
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
    cm::Texture::Kind kind = cm::Texture::FLAT;
};

// How one color attachment is written
struct Target {
    int mask, blend, bf[4];
};

struct Pipe {
    std::string label, vs, fs;
    int mode, cull, wire, depthTest, compare, depthWrite, logic, wantsDepth;
    std::vector<Target> targets;
    std::vector<int> formats;  // of the attachments it is compiled for in advance; empty: Minecraft's own
    float biasConst, biasSlope;
    std::vector<cm::Attribute> attrs;
    int stride;
    std::map<std::string, int> texelFormats;

    std::vector<Bind> binds;
    MTLVertexDescriptor *vd;
    id<MTLFunction> vf, ff;
    std::unordered_map<uint64_t, id<MTLRenderPipelineState>> variants;
    std::mutex lock;
    std::atomic<int> state{0};  // 0 compiling, 1 ready, 2 failed
};

static std::mutex readyLock;
static std::condition_variable readyCond;

// ---------------------------------------------------------------- progress of the GPU

static std::atomic<uint64_t> completed{0};
static std::atomic<uint64_t> gpuNanos{0};
static std::mutex doneLock;
static std::condition_variable doneCond;

static void markDone(uint64_t serial) {
    std::lock_guard<std::mutex> g(doneLock);
    if (serial > completed.load()) completed.store(serial);
    doneCond.notify_all();
}

// ---------------------------------------------------------------- names of uniforms and samplers

static std::mutex nameLock;
static std::unordered_map<std::string, int> nameIds;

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

static std::mutex poolLock;
static std::map<uint64_t, std::vector<id<MTLBuffer>>> pool;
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
        b.kind = s.textures[i].kind;
    }
}

static id<MTLFunction> compileMSL(const std::string &src, const std::string &label, const char *stage) {
    MTLCompileOptions *o = [MTLCompileOptions new];
    o.languageVersion = MTLLanguageVersion2_4;
    o.preserveInvariance = YES;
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
    d.fragmentFunction = p->ff;
    d.vertexDescriptor = p->vd;
    d.depthAttachmentPixelFormat = f.depth;
    for (int i = 0; i < f.n; i++) {
        MTLRenderPipelineColorAttachmentDescriptor *c = d.colorAttachments[i];
        c.pixelFormat = f.color[i];
        // What the shader does not write stays as it is
        Target t = i < (int)p->targets.size() ? p->targets[i] : Target{0, 0, {1, 0, 1, 0}};
        c.writeMask = t.mask;
        if (t.blend && t.mask && !p->logic) {
            c.blendingEnabled = YES;
            c.sourceRGBBlendFactor = (MTLBlendFactor)t.bf[0];
            c.destinationRGBBlendFactor = (MTLBlendFactor)t.bf[1];
            c.sourceAlphaBlendFactor = (MTLBlendFactor)t.bf[2];
            c.destinationAlphaBlendFactor = (MTLBlendFactor)t.bf[3];
        }
    }
    NSError *err = nil;
    id<MTLRenderPipelineState> s = [dev newRenderPipelineStateWithDescriptor:d error:&err];
    if (!s) LOG(@"pipeline %s: %@", p->label.c_str(), err.localizedDescription);
    p->variants[key] = s;
    return s;
}

static void compilePipe(Pipe *p) {
    @autoreleasepool {
        bool ok = false;
        cm::Program prog;
        std::string error;
        cm::Options opt;
        opt.points = p->mode == MTLPrimitiveTypePoint;
        opt.orReverse = p->logic == 1;
        if (!cm::translate(p->vs, p->fs, p->attrs, opt, prog, error)) {
            LOG(@"%s: %s", p->label.c_str(), error.c_str());
        } else {
            addBinds(p, prog.vertex, true);
            addBinds(p, prog.fragment, false);
            MTLVertexDescriptor *vd = [MTLVertexDescriptor vertexDescriptor];
            bool any = false, defaults = false;
            for (auto &in : prog.inputs) {
                MTLVertexAttributeDescriptor *a = vd.attributes[in.location];
                if (in.attribute >= 0) {
                    a.format = (MTLVertexFormat)p->attrs[in.attribute].format;
                    a.offset = p->attrs[in.attribute].offset;
                    a.bufferIndex = VERTEX_SLOT;
                    any = true;
                } else {
                    a.format = in.isInt ? MTLVertexFormatInt4 : in.isUint ? MTLVertexFormatUInt4 : MTLVertexFormatFloat4;
                    a.offset = 0;
                    a.bufferIndex = DEFAULT_SLOT;
                    defaults = true;
                }
            }
            if (any) vd.layouts[VERTEX_SLOT].stride = p->stride;
            if (defaults) {
                vd.layouts[DEFAULT_SLOT].stride = 16;
                vd.layouts[DEFAULT_SLOT].stepFunction = MTLVertexStepFunctionConstant;
                vd.layouts[DEFAULT_SLOT].stepRate = 0;
            }
            p->vd = vd;
            p->vf = compileMSL(prog.vertex.msl, p->label, "vertex");
            p->ff = compileMSL(prog.fragment.msl, p->label, "fragment");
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
    OP_MIPS, OP_CLEAR_FLOAT
};
enum Kind { K_BUF = 1, K_TEX, K_VIEW, K_SAMP, K_PIPE, K_MEMORY };

struct Garbage {
    uint64_t serial;
    int kind;
    void *ptr;
    id<MTLBuffer> memory;
    uint64_t cap;
};

static uint64_t cur = 1;
static std::deque<Garbage> garbage;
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
    int ibType;
    bool texDirty;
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

static void endRender() {
    if (enc) {
        [enc endEncoding];
        enc = nil;
    }
}

static void endBlit() {
    if (blit) {
        [blit endEncoding];
        blit = nil;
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

static void beginRender(Tex *const *colors, int n, int level, Tex *depth) {
    endRender();
    endBlit();
    MTLRenderPassDescriptor *d = [MTLRenderPassDescriptor renderPassDescriptor];
    Formats f;
    f.n = n;
    for (int i = 0; i < n; i++) {
        Tex *color = colors[i];
        f.color[i] = color->pf;
        MTLRenderPassColorAttachmentDescriptor *c = d.colorAttachments[i];
        c.texture = color->t;
        c.level = level;
        c.storeAction = MTLStoreActionStore;
        c.loadAction = MTLLoadActionLoad;
        if (color->clearPending && level == 0) {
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
        d.depthAttachment.storeAction = MTLStoreActionStore;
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
    Tex *any = n ? colors[0] : depth;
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

static std::map<uint64_t, id<MTLRenderPipelineState>> clearPipes;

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
        c = colors[i] = ps.color[i]->tex;
        same = same && es.color[i] == c;
        clear = clear || c->clearPending;
    }
    int level = ps.n ? ps.color[0]->base : 0;
    if (same && es.level == level && !(ps.n != 1 && (clear || (d && d->clearPending)))) {
        if (ps.n != 1) return;
        bool cc = c->clearPending, cd = d && d->clearPending;
        if (cc || cd) {
            clearQuad(cc ? c->cc : nullptr, cd ? &d->cd : nullptr, 0, 0, es.w, es.h);
            c->clearPending = false;
            if (d) d->clearPending = false;
        }
        return;
    }
    beginRender(colors, ps.n, level, d);
}

static id<MTLTexture> texelView(Buf *b, int format) {
    id<MTLTexture> t = b->texel[format];
    if (!t) {
        MTLPixelFormat pf = (MTLPixelFormat)format;
        NSUInteger bpp = pf == MTLPixelFormatRGBA8Unorm || pf == MTLPixelFormatR32Float ? 4 : 1;
        NSUInteger align = [dev minimumTextureBufferAlignmentForPixelFormat:pf];
        NSUInteger row = b->cap / align * align;
        MTLTextureDescriptor *d = [MTLTextureDescriptor textureBufferDescriptorWithPixelFormat:pf
                                                                                         width:row / bpp
                                                                               resourceOptions:MTLResourceStorageModeShared
                                                                                         usage:MTLTextureUsageShaderRead];
        t = b->texel[format] = [b->b newTextureWithDescriptor:d offset:0 bytesPerRow:row];
    }
    return t;
}

static bool passAttachment(Tex *t) {
    for (int i = 0; i < ps.n; i++) {
        if (t == ps.color[i]->tex) return true;
    }
    return ps.depth && t == ps.depth->tex;
}

static bool prepare() {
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
    id<MTLRenderPipelineState> s = variant(p, es.formats);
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
    if (ps.scissor) setScissor(ps.sx, ps.sy, ps.sw, ps.sh);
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
                    t = texelView(u, b.texelFormat);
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
            if (b.vs >= 0 && b.vs < MAX_SAMPLERS && es.vs[b.vs].a != sp) {
                es.vs[b.vs].a = sp;
                [enc setVertexSamplerState:sm atIndex:b.vs];
            }
            if (b.fs >= 0 && b.fs < MAX_SAMPLERS && es.fs[b.fs].a != sp) {
                es.fs[b.fs].a = sp;
                [enc setFragmentSamplerState:sm atIndex:b.fs];
            }
        } else {
            id<MTLBuffer> u = zeroBuffer;
            uint64_t off = 0;
            if (b.name == vertexName) {
                // Shaders that look at the other corners of their quad read the vertices as plain memory
                if (ps.vb) u = ps.vb->b;
            } else if (uniforms[b.name].pass == passNo) {
                Buf *x = uniforms[b.name].b;
                x->lastUse = cur;
                u = x->b;
                off = uniforms[b.name].off;
            }
            void *up = (__bridge void *)u;
            if (b.vs >= 0) {
                Bound &o = es.vb[b.vs];
                if (o.a != up) [enc setVertexBuffer:u offset:off atIndex:b.vs];
                else if (o.off != off) [enc setVertexBufferOffset:off atIndex:b.vs];
                o = {up, off};
            }
            if (b.fs >= 0) {
                Bound &o = es.fb[b.fs];
                if (o.a != up) [enc setFragmentBuffer:u offset:off atIndex:b.fs];
                else if (o.off != off) [enc setFragmentBufferOffset:off atIndex:b.fs];
                o = {up, off};
            }
        }
    }
    if (ps.vb) {
        ps.vb->lastUse = cur;
        void *v = (__bridge void *)ps.vb->b;
        if (es.vb[VERTEX_SLOT].a != v) {
            es.vb[VERTEX_SLOT].a = v;
            [enc setVertexBuffer:ps.vb->b offset:0 atIndex:VERTEX_SLOT];
        }
    }
    if (!es.vb[DEFAULT_SLOT].a) {
        es.vb[DEFAULT_SLOT].a = (__bridge void *)zeroBuffer;
        [enc setVertexBuffer:zeroBuffer offset:0 atIndex:DEFAULT_SLOT];
    }
    return true;
}

static id<MTLBuffer> fanIndices;
static int fanCount = 0;

static void draw(int first, int count, int instances) {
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
                       indexBuffer:fanIndices indexBufferOffset:0 instanceCount:instances baseVertex:first baseInstance:0];
        return;
    }
    [enc drawPrimitives:(MTLPrimitiveType)ps.pipe->mode vertexStart:first vertexCount:count instanceCount:instances];
}

static void drawIndexed(int baseVertex, int firstIndex, int count, int instances) {
    if (count <= 0 || !ps.ib || !prepare()) return;
    if (ps.pipe->mode == MODE_FAN) return;
    ps.ib->lastUse = cur;
    int size = ps.ibType == MTLIndexTypeUInt32 ? 4 : 2;
    [enc drawIndexedPrimitives:(MTLPrimitiveType)ps.pipe->mode indexCount:count indexType:(MTLIndexType)ps.ibType
                   indexBuffer:ps.ib->b indexBufferOffset:(uint64_t)firstIndex * size
                 instanceCount:instances baseVertex:baseVertex baseInstance:0];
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
            dst->texel.clear();
            dst->lastUse = dst->lastUpload = 0;
            memcpy(dst->p, src->p + srcOff, len);
            return;
        }
    }
    id<MTLBlitCommandEncoder> e = uploadBlit(dst->lastUse);
    [e copyFromBuffer:src->b sourceOffset:srcOff toBuffer:dst->b destinationOffset:dstOff size:(len + 3) & ~3ull];
    if (e == blit) dst->lastUse = cur;
    else dst->lastUpload = cur;
}

static void present(View *v) {
    flushClear(v->tex);
    endRender();
    endBlit();
    if (!layer) return;
    CGSize size = CGSizeMake(std::max(1, v->tex->w >> v->base), std::max(1, v->tex->h >> v->base));
    if (!CGSizeEqualToSize(layer.drawableSize, size)) layer.drawableSize = size;
    id<CAMetalDrawable> drawable = [layer nextDrawable];
    if (!drawable) return;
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
    if (preBlit) {
        [preBlit endEncoding];
        preBlit = nil;
        [cbPre commit];
        cbPre = nil;
    }
    id<MTLCommandBuffer> c = mainCommands();
    [c addCompletedHandler:^(id<MTLCommandBuffer> b) {
        if (b.error) LOG(@"frame %llu: %@", serial, b.error);
        double t = b.GPUEndTime - b.GPUStartTime;
        if (t > 0) gpuNanos.store((uint64_t)(t * 1e9));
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

static void run(const uint8_t *data, size_t len) {
    Reader r = {data};
    const uint8_t *end = data + len;
    while (r.p < end) {
        int op = r.i(), a = r.i();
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
                beginPass(d, a);
                for (int i = 0; i < a; i++) ps.color[i] = r.o<View>();
                break;
            }
            case OP_MIPS: {
                Tex *t = r.o<Tex>();
                flushClear(t);
                if (t->mips > 1) [mainBlit() generateMipmapsForTexture:t->t];
                t->lastUse = cur;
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
            case OP_VB: ps.vb = r.o<Buf>(); break;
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
                if (!(enc && es.n == 1 && es.color[0] == c && es.depth == d && es.level == 0) || c->clearPending || d->clearPending) beginRender(&c, 1, 0, d);
                float col[4] = {(argb >> 16 & 255) / 255.f, (argb >> 8 & 255) / 255.f, (argb & 255) / 255.f, (argb >> 24) / 255.f};
                float zf = (float)z;
                clearQuad(col, &zf, x, y, w, h);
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
                [e copyFromBuffer:src->b sourceOffset:off sourceBytesPerRow:row sourceBytesPerImage:row * h
                       sourceSize:MTLSizeMake(w, h, 1) toTexture:t->t destinationSlice:(a >> 8) destinationLevel:(a & 255)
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
static std::mutex subLock;
static std::condition_variable subCond;
static std::deque<Block> subs;
static std::vector<uint8_t *> freeBlocks;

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
"}\n";

static bool start() {
    dev = MTLCreateSystemDefaultDevice();
    if (!dev) return false;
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
    d.storageMode = MTLStorageModeShared;
    dummyTexture = [dev newTextureWithDescriptor:d];
    uint32_t white = 0xffffffff;
    [dummyTexture replaceRegion:MTLRegionMake2D(0, 0, 1, 1) mipmapLevel:0 withBytes:&white bytesPerRow:4];
    MTLTextureDescriptor *c = [MTLTextureDescriptor textureCubeDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm size:1 mipmapped:NO];
    c.storageMode = MTLStorageModeShared;
    dummyCube = [dev newTextureWithDescriptor:c];
    MTLTextureDescriptor *v = [MTLTextureDescriptor new];
    v.textureType = MTLTextureType3D;
    v.pixelFormat = MTLPixelFormatRGBA8Unorm;
    v.storageMode = MTLStorageModeShared;
    dummyVolume = [dev newTextureWithDescriptor:v];
    MTLTextureDescriptor *z = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatDepth32Float width:1 height:1 mipmapped:NO];
    z.storageMode = MTLStorageModePrivate;
    dummyDepth = [dev newTextureWithDescriptor:z];
    vertexName = nameId("CmVertices");
    dummySampler = [dev newSamplerStateWithDescriptor:[MTLSamplerDescriptor new]];
    compileQueue = [NSOperationQueue new];
    compileQueue.maxConcurrentOperationCount = std::max(2, (int)NSProcessInfo.processInfo.activeProcessorCount - 1);
    compileQueue.qualityOfService = NSQualityOfServiceUserInitiated;
    pthread_t t;
    pthread_create(&t, nullptr, drawingThread, nullptr);
    pthread_detach(t);
    return true;
}

static void attachLayer(void *surface) {
    layer = nil;
#if TARGET_OS_OSX
    layer = [CAMetalLayer layer];
    layer.displaySyncEnabled = NO;
    if (surface) {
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
        d.textureType = (usage & 16) ? MTLTextureTypeCube : MTLTextureType2D;
        d.pixelFormat = (MTLPixelFormat)format;
        d.width = w;
        d.height = h;
        // OpenGL takes more levels than the size allows (16x16 with 6), Metal does not. The extra ones have no pixels.
        int most = 1;
        while (std::max(w, h) >> most) most++;
        mips = std::min(mips, most);
        d.mipmapLevelCount = mips;
        d.storageMode = MTLStorageModePrivate;
        d.usage = MTLTextureUsageShaderRead | ((usage & 8) ? MTLTextureUsageRenderTarget : 0);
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
        o->depth = d.pixelFormat == MTLPixelFormatDepth32Float;
        o->bpp = format == MTLPixelFormatR8Unorm || format == MTLPixelFormatR8Sint ? 1 : 4;  // of Minecraft's own formats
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
        env->GetIntArrayRegion(targets, 0, (jsize)p->targets.size() * 6, (jint *)p->targets.data());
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
