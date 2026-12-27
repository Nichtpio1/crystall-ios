// Crystall GL: the OpenGL that Minecraft and its mods use, drawn directly with Metal.
//
// For the versions of Minecraft that call OpenGL themselves (Crystall Metal, the mod, replaces Minecraft's own drawing
// classes instead, which only newer versions have). Every gl function below does its work at once on the thread that calls
// it; nothing is translated to OpenGL ES in between.
//
// Coordinates: everything is kept the way OpenGL does it. The vertex shaders flip y, so row 0 of every
// render target is the bottom of the picture; only presenting turns it around.
//
// Copyright (C) 2026 Nichtpino1. GPL-3.0-or-later, see LICENSE in the repository.

#import <CommonCrypto/CommonDigest.h>
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#include <dlfcn.h>
#import <QuartzCore/CAMetalLayer.h>
#include <TargetConditionals.h>
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#endif
#include <atomic>
#include <condition_variable>
#include <deque>
#include <functional>
#include <map>
#include <mutex>
#include <set>
#include <string>
#include <unordered_map>
#include <vector>

#define GL_GLEXT_PROTOTYPES
#define GLAPI extern __attribute__((visibility("default")))
#include "GL/glcorearb.h"
#include "glsl.h"

#define LOG(fmt, ...) NSLog(@"[CrystallGL] " fmt, ##__VA_ARGS__)
#define API extern "C" __attribute__((visibility("default")))
extern "C" void *objc_autoreleasePoolPush(void);
extern "C" void objc_autoreleasePoolPop(void *);

// Not in the core headers, but asked for by older versions of Minecraft
enum { LUMINANCE = 0x1909, LUMINANCE_ALPHA = 0x190A, INTENSITY = 0x8049, ALPHA8 = 0x803C, LUMINANCE8 = 0x8040, LUMINANCE8_ALPHA8 = 0x8045, INTENSITY8 = 0x804B };

static const int UNITS = 32, ATTRIBUTES = 16, COLORS = 8, UBOS = 36;
static const int VERTEX_SLOT = 30;    // Metal's buffer index of the first vertex buffer, the others below it
static const int CONSTANT_SLOT = 14;  // attributes that are switched off

static id<MTLDevice> dev;
static id<MTLCommandQueue> queue;
static CAMetalLayer *layer;
static id<MTLSamplerState> plainSampler;
static id<MTLTexture> blackTexture, blackCube, blackVolume, blackArray;
static bool apple;  // Apple's own graphics chips can read the color that is already there

// ---------------------------------------------------------------- progress of the GPU

static uint64_t cur = 1;  // the frame part that is being written
static std::atomic<uint64_t> completed{0}, gpuNanos{0};
static std::mutex &doneLock = *new std::mutex;
static std::condition_variable &doneCond = *new std::condition_variable;

static GLenum lastError = 0;
static void fail(GLenum e) { if (!lastError) lastError = e; }

// ---------------------------------------------------------------- memory

static std::map<uint64_t, std::vector<id<MTLBuffer>>> &pool = *new std::map<uint64_t, std::vector<id<MTLBuffer>>>;
static uint64_t poolBytes = 0;

struct Garbage { uint64_t serial; id thing; uint64_t cap; };
static std::deque<Garbage> &garbage = *new std::deque<Garbage>;
// Everything used stays alive until the GPU is done with it, so Metal does not have to retain it
static void drop(id thing, uint64_t cap = 0) { if (thing) garbage.push_back({cur, thing, cap}); }

static uint64_t sizeClass(uint64_t n) {
    if (n <= 256) return 256;
    uint64_t p = 256;
    while (p * 2 <= n) p *= 2;
    uint64_t step = p / 4;
    return (n + step - 1) / step * step;
}

static id<MTLBuffer> takeMemory(uint64_t cap) {
    auto it = pool.find(cap);
    if (it != pool.end() && !it->second.empty()) {
        id<MTLBuffer> b = it->second.back();
        it->second.pop_back();
        poolBytes -= cap;
        return b;
    }
    return [dev newBufferWithLength:cap options:MTLResourceStorageModeShared];
}

static void collect() {
    uint64_t done = completed.load();
    while (!garbage.empty() && garbage.front().serial <= done) {
        Garbage &g = garbage.front();
        if (g.cap && g.cap <= (16ull << 20) && poolBytes + g.cap <= (96ull << 20)) {
            pool[g.cap].push_back(g.thing);
            poolBytes += g.cap;
        }
        garbage.pop_front();
    }
}

// Room for what goes to the GPU once: pixels, big blocks of uniforms
static id<MTLBuffer> stage;
static uint64_t stageAt = 0, stageUsed = 0;
static const uint64_t STAGE = 4ull << 20;
struct Room { id<MTLBuffer> b; uint64_t off; uint8_t *p; };
static int roomStays;  // for so many frame parts longer: the shadows of the next picture want the animals of this one (pack.inc)
static void dropRoom(id<MTLBuffer> b, uint64_t cap) { garbage.push_back({cur + roomStays, b, cap}); }
static Room room(uint64_t n, uint64_t align = 256) {
    stageUsed += n;
    if (n > STAGE / 2) {
        uint64_t cap = sizeClass(n);
        id<MTLBuffer> b = takeMemory(cap);
        dropRoom(b, cap);
        return {b, 0, (uint8_t *)b.contents};
    }
    uint64_t at = (stageAt + align - 1) / align * align;
    if (!stage || at + n > STAGE) {
        if (stage) dropRoom(stage, STAGE);
        stage = takeMemory(STAGE);
        at = 0;
    }
    stageAt = at + n;
    return {stage, at, (uint8_t *)stage.contents + at};
}

// ---------------------------------------------------------------- objects

struct Buf {
    id<MTLBuffer> b;
    uint8_t *p = nullptr;
    uint64_t size = 0, cap = 0;
    uint64_t lastUse = 0;   // by the GPU at all
    uint64_t lastMain = 0;  // by the frame part that is being written, not only by an upload before it
    uint64_t gpuWrite = 0;  // written by the GPU
    bool fixed = false;     // glBufferStorage: the memory never moves
    GLbitfield flags = 0;
    bool mapped = false;
    uint64_t mapOff = 0, mapLen = 0;
    GLbitfield access = 0;
    // For pack.inc: how often its contents changed, and what was worked out from them
    uint32_t changed = 0, extraOf = ~0u;
    int extraCount = 0;
    Buf *extra = nullptr;
    bool thing = false;
};

struct Format {
    MTLPixelFormat pf = MTLPixelFormatInvalid;
    int bytes = 0, channels = 0;
    char kind = 'n';  // n: 0..1, f: float, h: half, i/u: whole numbers, d: depth, s: depth and stencil, p: packed
    GLenum format = 0, type = 0;  // what the pixels look like in memory
    bool opaque = false;          // OpenGL has no alpha there
    int swizzle = 0;              // 1: luminance, 2: luminance and alpha, 3: intensity, 4: alpha
};

struct Params {
    GLenum min = GL_NEAREST_MIPMAP_LINEAR, mag = GL_LINEAR, wrap[3] = {GL_REPEAT, GL_REPEAT, GL_REPEAT}, compare = GL_NONE, func = GL_LEQUAL;
    float minLod = -1000, maxLod = 1000, aniso = 1;
};

// What 16 x 16 pixels of a picture look like, see pack.inc
struct Cell { uint8_t r = 0, g = 0, b = 0, a = 0, clear = 255, uneven = 0; };

struct Tex {
    GLuint name = 0;
    GLenum target = 0, internal = 0;
    Format f;
    id<MTLTexture> t, view;       // view: with another order of the colors or fewer levels
    int w = 0, h = 0, d = 1, levels = 0;  // levels: the ones that were given so far
    int base = 0, maxLevel = 1000;
    GLenum swizzle[4] = {GL_RED, GL_GREEN, GL_BLUE, GL_ALPHA};
    Params p;
    id<MTLSamplerState> sampler;
    uint64_t lastMain = 0;
    Buf *buffer = nullptr;        // GL_TEXTURE_BUFFER
    id<MTLBuffer> viewOf;
    uint64_t viewSize = 0;
    int refs = 1;                 // the name, and framebuffers it hangs on
    std::vector<Cell> cells;
};

struct Samp { Params p; id<MTLSamplerState> s; };

struct Attachment {
    Tex *t = nullptr;
    int level = 0, slice = 0;
    bool operator==(const Attachment &o) const { return t == o.t && level == o.level && slice == o.slice; }
};

struct Fbo {
    Attachment color[COLORS], depth, stencil;
    GLenum draw[COLORS] = {GL_COLOR_ATTACHMENT0}, read = GL_COLOR_ATTACHMENT0;
};

struct Attribute {
    bool on = false, norm = false, integer = false;
    int size = 4, stride = 0, divisor = 0;
    GLenum type = GL_FLOAT;
    uint64_t off = 0;
    Buf *buf = nullptr;
};

struct Layout {  // the attributes, sorted into Metal's vertex buffers
    int n = 0;
    struct { Buf *buf; uint64_t off; } bufs[ATTRIBUTES];
};

struct Vao {
    Attribute a[ATTRIBUTES];
    Attribute c[ATTRIBUTES];      // glVertexPointer and the others of the old kind, see old.h
    Buf *index = nullptr;
    bool dirty = true;
    Layout layout;
    struct Key {
        uint8_t slot[ATTRIBUTES], type[ATTRIBUTES];  // type 0: off
        uint16_t off[ATTRIBUTES], stride[ATTRIBUTES], divisor[ATTRIBUTES];
    } key;
};

struct Shader { GLenum type; std::string src, log; bool ok = false, compiled = false; int refs = 1; };

struct PipeKey {
    Vao::Key v;
    uint16_t color[COLORS], depth, stencil;
    uint8_t mask[COLORS], blend[COLORS];
    uint8_t bf[4], op[2], logic, shape, alpha;
};

struct Prog {
    std::vector<Shader *> shaders;
    glsl::Options opt;
    glsl::Program g;
    std::string vs, fs, log;
    bool linked = false, dead = false;
    struct Place { int uniform, element, sampler; };
    std::vector<Place> places;               // what a uniform location stands for
    std::vector<int> firstPlace, samplerPlace;
    std::vector<std::vector<int>> units;     // per sampler: the texture units
    std::vector<int> binding;                // per block
    std::vector<uint8_t> data[2];
    uint64_t version[2] = {1, 1};
    id<MTLFunction> vf, ff, ffLogic, ffTest[9];  // ffTest: with one of the alpha tests
    id<MTLLibrary> testLibrary;
    std::set<std::string> cast;              // see Options::casts
    bool broken = false;
    std::vector<std::pair<PipeKey, id<MTLRenderPipelineState>>> pipes;
    size_t last = 0;
    struct Builtin { int place, what, i; };
    std::vector<Builtin> builtin;            // uniforms that OpenGL fills in itself, see old.inc
    bool looked = false;
    uint64_t given = 0;
    bool pack = false;                       // one of the Crystall shader, see pack.inc
};

struct Query { uint64_t serial = 0; bool seen = false; };

static std::unordered_map<GLuint, Buf *> &bufs = *new std::unordered_map<GLuint, Buf *>;
static std::unordered_map<GLuint, Tex *> &texs = *new std::unordered_map<GLuint, Tex *>, &rbos = *new std::unordered_map<GLuint, Tex *>;
static std::unordered_map<GLuint, Fbo *> &fbos = *new std::unordered_map<GLuint, Fbo *>;
static std::unordered_map<GLuint, Vao *> &vaos = *new std::unordered_map<GLuint, Vao *>;
static std::unordered_map<GLuint, Samp *> &samps = *new std::unordered_map<GLuint, Samp *>;
static std::unordered_map<GLuint, Shader *> &shaders = *new std::unordered_map<GLuint, Shader *>;
static std::unordered_map<GLuint, Prog *> &progs = *new std::unordered_map<GLuint, Prog *>;
static std::unordered_map<GLuint, Query> &queries = *new std::unordered_map<GLuint, Query>;
static GLuint nextName = 1;

template <class M> static typename M::mapped_type find(M &m, GLuint n) {
    auto it = m.find(n);
    return it == m.end() ? typename M::mapped_type() : it->second;
}

// ---------------------------------------------------------------- the state of OpenGL

static struct State {
    GLuint array = 0, uniform = 0, copyRead = 0, copyWrite = 0, pack = 0, unpack = 0, texture = 0, indirect = 0;
    struct { Buf *b; uint64_t off, size; } ubo[UBOS] = {};
    GLuint vao = 0, prog = 0, drawFbo = 0, readFbo = 0, rbo = 0;
    int unit = 0;
    std::map<GLenum, GLuint> tex[UNITS];
    GLuint samp[UNITS] = {};
    uint32_t blendOn = 0;
    GLenum bf[4] = {GL_ONE, GL_ZERO, GL_ONE, GL_ZERO}, op[2] = {GL_FUNC_ADD, GL_FUNC_ADD};
    float blendColor[4] = {0, 0, 0, 0};
    uint8_t mask[COLORS] = {15, 15, 15, 15, 15, 15, 15, 15};
    bool depthTest = false, depthMask = true, scissorOn = false, cull = false, stencilOn = false, offsetFill = false, logicOn = false, clamp = false, restart = false;
    GLenum depthFunc = GL_LESS, cullFace = GL_BACK, front = GL_CCW, logic = GL_COPY, fill = GL_FILL;
    struct { GLenum func = GL_ALWAYS, sfail = GL_KEEP, dfail = GL_KEEP, pass = GL_KEEP; int ref = 0; GLuint read = ~0u, write = ~0u; } st[2];
    float biasSlope = 0, biasUnits = 0;
    int viewport[4] = {0, 0, 0, 0}, scissor[4] = {0, 0, 0, 0};
    float near = 0, far = 1;
    float clearColor[4] = {0, 0, 0, 0}, clearDepth = 1;
    int clearStencil = 0;
    float constant[ATTRIBUTES][4];
    int upRow = 0, upSkipRows = 0, upSkipPixels = 0, upAlign = 4, upHeight = 0, upSkipImages = 0, packRow = 0, packSkipRows = 0, packSkipPixels = 0, packAlign = 4;
    std::map<GLenum, bool> other;
} &S = *new State;

// The picture of the window
static Tex *backColor, *backDepth;
static Fbo *backFbo;

static Fbo *fboOf(GLuint n) {
    Fbo *f = n ? find(fbos, n) : nullptr;
    return f ?: backFbo;
}
static Vao *zeroVao;  // only the old OpenGL has one without a name
static Vao *vaoNow() { return S.vao ? find(vaos, S.vao) : zeroVao; }
static Buf *looseIndex;  // the index buffer while there is no vertex array: Minecraft 1.21.5 and newer fills its first ones that way

#include "old.h"

// ---------------------------------------------------------------- command buffers

static id<MTLCommandBuffer> cbMain, cbPre;
static id<MTLBlitCommandEncoder> blit, preBlit;
static id<MTLRenderCommandEncoder> enc;

static struct Pass {
    Attachment color[COLORS], depth, stencil;
    int w = 0, h = 0;
    uint16_t fcolor[COLORS] = {}, fdepth = 0, fstencil = 0;
    bool opaque[COLORS] = {};
    bool drew = false;
} P;

// What the open encoder has set, so nothing is set twice
static struct Applied {
    void *pipe, *depth;
    Prog *prog;
    uint64_t version[2];
    int viewport[4], scissor[4];
    float near, far, bias[2], blend[4];
    int cull, front, fill, clamp, sref[2];
    void *vb[31], *fb[31], *vt[31], *ft[31], *vs[16], *fs[16];
    uint64_t vo[31], fo[31];
    bool first;
} A;

// A clear that waits for the pass it belongs to
static struct { bool on = false; GLbitfield bits = 0; Attachment color[COLORS], depth, stencil; float c[4], d; int s; } pend;

static id<MTLCommandBuffer> newCommands() {
    MTLCommandBufferDescriptor *d = [MTLCommandBufferDescriptor new];
    d.retainedReferences = NO;
    return [queue commandBufferWithDescriptor:d];
}
static id<MTLCommandBuffer> mainCommands() {
    if (!cbMain) cbMain = newCommands();
    return cbMain;
}
static void endRender() {
    if (enc) [enc endEncoding];
    enc = nil;
}
static void endBlit() {
    if (blit) [blit endEncoding];
    blit = nil;
}
static void flushPend();
static id<MTLBlitCommandEncoder> mainBlit() {
    flushPend();
    endRender();
    if (!blit) blit = [mainCommands() blitCommandEncoder];
    return blit;
}
// Uploads to something this frame part has not looked at yet run before it: the render pass can stay open
static id<MTLBlitCommandEncoder> uploadBlit(uint64_t lastMain) {
    if (lastMain == cur) return mainBlit();
    if (!preBlit) {
        cbPre = newCommands();
        preBlit = [cbPre blitCommandEncoder];
    }
    return preBlit;
}

static void told(id<MTLCommandBuffer> b) {
    static std::atomic<int> n{0};
    if (b.error && n++ < 5) LOG(@"%@", b.error);  // in the background every frame fails, a few lines are enough
}

static void commit(id<CAMetalDrawable> drawable = nil) {
    flushPend();
    endRender();
    endBlit();
    if (preBlit) {
        [preBlit endEncoding];
        [cbPre addCompletedHandler:^(id<MTLCommandBuffer> b) { told(b); }];
        [cbPre commit];
        preBlit = nil;
        cbPre = nil;
    }
    id<MTLCommandBuffer> c = mainCommands();
    if (drawable) [c presentDrawable:drawable];
    uint64_t serial = cur;
    [c addCompletedHandler:^(id<MTLCommandBuffer> b) {
        told(b);
        double t = b.GPUEndTime - b.GPUStartTime;
        if (t > 0) gpuNanos.store((uint64_t)(t * 1e9));
        std::lock_guard<std::mutex> g(doneLock);
        if (serial > completed.load()) completed.store(serial);
        doneCond.notify_all();
    }];
    [c commit];
    cbMain = nil;
    cur++;
    stageUsed = 0;
    collect();
}

static bool waitFor(uint64_t serial, uint64_t nanos = ~0ull) {
    if (completed.load() >= serial) return true;
    if (serial >= cur) commit();
    if (!nanos) return completed.load() >= serial;
    std::unique_lock<std::mutex> g(doneLock);
    auto done = [&] { return completed.load() >= serial; };
    if (nanos > 20000000000ull) {
        // A GPU that never answers must not stop the game for ever
        if (!doneCond.wait_for(g, std::chrono::seconds(20), done)) LOG(@"the graphics chip does not answer");
        return done();
    }
    return doneCond.wait_for(g, std::chrono::nanoseconds(nanos), done);
}
static void finishAll() { waitFor(cur); }

// While much is loaded without a picture in between
static void relieve() { if (stageUsed > (64ull << 20)) { commit(); if (cur > 4) waitFor(cur - 4); } }

// ---------------------------------------------------------------- buffers

static bool busy(const Buf *b) { return b->lastUse > completed.load(); }

static void newRoom(Buf *b, uint64_t size) {
    uint64_t cap = sizeClass(size);
    if (b->b && b->cap == cap && !busy(b)) { b->size = size; return; }
    if (b->b) drop(b->b, b->fixed ? 0 : b->cap);
    b->b = takeMemory(cap);
    b->p = (uint8_t *)b->b.contents;
    b->size = size;
    b->cap = cap;
    b->lastUse = b->lastMain = b->gpuWrite = 0;
}

// New memory with the same contents, for the CPU to change while the GPU still reads the old one
static void moveAway(Buf *b) {
    if (b->gpuWrite > completed.load()) waitFor(b->gpuWrite);
    if (!busy(b)) return;
    if (b->fixed) { waitFor(b->lastUse); return; }
    id<MTLBuffer> old = b->b;
    const uint8_t *from = b->p;
    uint64_t cap = b->cap;
    b->b = takeMemory(cap);
    b->p = (uint8_t *)b->b.contents;
    memcpy(b->p, from, b->size);
    drop(old, cap);
    b->lastUse = b->lastMain = b->gpuWrite = 0;
}

static void writeBuf(Buf *b, uint64_t off, uint64_t n, const void *data) {
    if (!n || !data || off + n > b->size) return;
    b->changed++;
    if (!busy(b)) { memcpy(b->p + off, data, n); return; }
    if (n == b->size && !b->fixed) { newRoom(b, n); memcpy(b->p, data, n); return; }
    if (off % 4 || n % 4) { moveAway(b); memcpy(b->p + off, data, n); return; }
    Room r = room(n);
    memcpy(r.p, data, n);
    bool main = b->lastMain == cur;
    [uploadBlit(b->lastMain) copyFromBuffer:r.b sourceOffset:r.off toBuffer:b->b destinationOffset:off size:n];
    b->lastUse = b->gpuWrite = cur;
    if (main) b->lastMain = cur;
}

static GLuint *boundBuffer(GLenum target) {
    switch (target) {
        case GL_ARRAY_BUFFER: return &S.array;
        case GL_UNIFORM_BUFFER: return &S.uniform;
        case GL_COPY_READ_BUFFER: return &S.copyRead;
        case GL_COPY_WRITE_BUFFER: return &S.copyWrite;
        case GL_PIXEL_PACK_BUFFER: return &S.pack;
        case GL_PIXEL_UNPACK_BUFFER: return &S.unpack;
        case GL_TEXTURE_BUFFER: return &S.texture;
        case GL_DRAW_INDIRECT_BUFFER: return &S.indirect;
        default: return nullptr;
    }
}
static Buf *bufferAt(GLenum target) {
    if (target == GL_ELEMENT_ARRAY_BUFFER) return vaoNow() ? vaoNow()->index : looseIndex;
    GLuint *n = boundBuffer(target);
    return n && *n ? find(bufs, *n) : nullptr;
}

void glGenBuffers(GLsizei n, GLuint *out) { for (int i = 0; i < n; i++) bufs[out[i] = nextName++] = new Buf; }
void glDeleteBuffers(GLsizei n, const GLuint *names) {
    for (int i = 0; i < n; i++) {
        Buf *b = names[i] ? find(bufs, names[i]) : nullptr;
        if (!b) continue;
        for (GLuint *p : {&S.array, &S.uniform, &S.copyRead, &S.copyWrite, &S.pack, &S.unpack, &S.texture, &S.indirect}) if (*p == names[i]) *p = 0;
        if (looseIndex == b) looseIndex = nullptr;
        for (auto &v : vaos) {
            if (v.second->index == b) v.second->index = nullptr;
            for (auto &a : v.second->a) if (a.buf == b) a.buf = nullptr, v.second->dirty = true;
            for (auto &a : v.second->c) if (a.buf == b) a.buf = nullptr, a.off = 0;
        }
        if (zeroVao) {
            if (zeroVao->index == b) zeroVao->index = nullptr;
            for (auto &a : zeroVao->a) if (a.buf == b) a.buf = nullptr, a.off = 0;
            for (auto &a : zeroVao->c) if (a.buf == b) a.buf = nullptr, a.off = 0;
        }
        for (auto &u : S.ubo) if (u.b == b) u.b = nullptr;
        for (auto &t : texs) if (t.second && t.second->buffer == b) t.second->buffer = nullptr;
        packForget(b);
        if (b->b) drop(b->b, b->fixed ? 0 : b->cap);
        bufs.erase(names[i]);
        delete b;
    }
}
GLboolean glIsBuffer(GLuint n) { return n && find(bufs, n); }
void glBindBuffer(GLenum target, GLuint n) {
    if (n && !find(bufs, n)) { bufs[n] = new Buf; nextName = std::max(nextName, n + 1); }
    if (target == GL_ELEMENT_ARRAY_BUFFER) { (vaoNow() ? vaoNow()->index : looseIndex) = n ? find(bufs, n) : nullptr; return; }
    if (GLuint *p = boundBuffer(target)) *p = n;
}
void glBufferData(GLenum target, GLsizeiptr size, const void *data, GLenum) {
    Buf *b = bufferAt(target);
    if (!b) return fail(GL_INVALID_OPERATION);
    b->mapped = false;
    b->changed++;
    newRoom(b, size);
    if (data) memcpy(b->p, data, size);
}
void glBufferStorage(GLenum target, GLsizeiptr size, const void *data, GLbitfield flags) {
    Buf *b = bufferAt(target);
    if (!b) return fail(GL_INVALID_OPERATION);
    newRoom(b, size);
    b->fixed = flags & (GL_MAP_PERSISTENT_BIT | GL_MAP_COHERENT_BIT);
    b->flags = flags;
    if (data) memcpy(b->p, data, size);
}
void glBufferSubData(GLenum target, GLintptr off, GLsizeiptr n, const void *data) { if (Buf *b = bufferAt(target)) writeBuf(b, off, n, data); }
void glGetBufferSubData(GLenum target, GLintptr off, GLsizeiptr n, void *data) {
    Buf *b = bufferAt(target);
    if (!b || off + n > (GLsizeiptr)b->size) return;
    if (b->gpuWrite > completed.load()) waitFor(b->gpuWrite);
    memcpy(data, b->p + off, n);
}
void *glMapBufferRange(GLenum target, GLintptr off, GLsizeiptr n, GLbitfield access) {
    Buf *b = bufferAt(target);
    if (!b || !b->b || off < 0 || off + n > (GLsizeiptr)b->size) { fail(GL_INVALID_OPERATION); return nullptr; }
    if (!(access & (GL_MAP_UNSYNCHRONIZED_BIT | GL_MAP_PERSISTENT_BIT))) {
        if (!(access & GL_MAP_WRITE_BIT)) {
            if (b->gpuWrite > completed.load()) waitFor(b->gpuWrite);
        } else if (busy(b)) {
            bool all = (access & GL_MAP_INVALIDATE_BUFFER_BIT) || ((access & GL_MAP_INVALIDATE_RANGE_BIT) && n == (GLsizeiptr)b->size);
            if (all && !b->fixed) newRoom(b, b->size);
            else moveAway(b);
        }
    }
    b->mapped = true;
    if (access & GL_MAP_WRITE_BIT) b->changed++;
    b->mapOff = off;
    b->mapLen = n;
    b->access = access;
    return b->p + off;
}
void *glMapBuffer(GLenum target, GLenum access) {
    Buf *b = bufferAt(target);
    if (!b) return nullptr;
    return glMapBufferRange(target, 0, b->size, access == GL_READ_ONLY ? GL_MAP_READ_BIT : access == GL_WRITE_ONLY ? GL_MAP_WRITE_BIT : GL_MAP_READ_BIT | GL_MAP_WRITE_BIT);
}
GLboolean glUnmapBuffer(GLenum target) {
    if (Buf *b = bufferAt(target)) b->mapped = false;
    return GL_TRUE;
}
void glFlushMappedBufferRange(GLenum, GLintptr, GLsizeiptr) {}
void glCopyBufferSubData(GLenum from, GLenum to, GLintptr a, GLintptr c, GLsizeiptr n) {
    Buf *s = bufferAt(from), *d = bufferAt(to);
    if (!s || !d || !n || a + n > (GLsizeiptr)s->size || c + n > (GLsizeiptr)d->size) return;
    if (!busy(s) && !busy(d)) { memmove(d->p + c, s->p + a, n); return; }
    if (a % 4 || c % 4 || n % 4) { finishAll(); memmove(d->p + c, s->p + a, n); return; }
    [mainBlit() copyFromBuffer:s->b sourceOffset:a toBuffer:d->b destinationOffset:c size:n];
    s->lastUse = s->lastMain = d->lastUse = d->lastMain = d->gpuWrite = cur;
}
void glBindBufferRange(GLenum target, GLuint i, GLuint n, GLintptr off, GLsizeiptr size) {
    glBindBuffer(target, n);
    if (target == GL_UNIFORM_BUFFER && i < UBOS) S.ubo[i] = {n ? find(bufs, n) : nullptr, (uint64_t)off, (uint64_t)size};
}
void glBindBufferBase(GLenum target, GLuint i, GLuint n) { glBindBufferRange(target, i, n, 0, 0); }
void glGetBufferParameteriv(GLenum target, GLenum what, GLint *out) {
    Buf *b = bufferAt(target);
    if (!b) return;
    switch (what) {
        case GL_BUFFER_SIZE: *out = (GLint)b->size; break;
        case GL_BUFFER_MAPPED: *out = b->mapped; break;
        case GL_BUFFER_USAGE: *out = GL_STATIC_DRAW; break;
        case GL_BUFFER_MAP_LENGTH: *out = (GLint)b->mapLen; break;
        case GL_BUFFER_MAP_OFFSET: *out = (GLint)b->mapOff; break;
        default: *out = 0;
    }
}

// ---------------------------------------------------------------- textures

static Format formatOf(GLenum internal, GLenum format, GLenum type) {
    #define F(pf, bytes, ch, kind, fmt, ty) Format{MTLPixelFormat##pf, bytes, ch, kind, fmt, ty}
    Format f;
    switch (internal) {
        case GL_RED: case 1: case GL_R8: return F(R8Unorm, 1, 1, 'n', GL_RED, GL_UNSIGNED_BYTE);
        case GL_RG: case GL_RG8: return F(RG8Unorm, 2, 2, 'n', GL_RG, GL_UNSIGNED_BYTE);
        case LUMINANCE: case LUMINANCE8: f = F(R8Unorm, 1, 1, 'n', GL_RED, GL_UNSIGNED_BYTE); f.swizzle = 1; return f;
        case INTENSITY: case INTENSITY8: f = F(R8Unorm, 1, 1, 'n', GL_RED, GL_UNSIGNED_BYTE); f.swizzle = 3; return f;
        case GL_ALPHA: case ALPHA8: f = F(R8Unorm, 1, 1, 'n', GL_RED, GL_UNSIGNED_BYTE); f.swizzle = 4; return f;
        case 2: case LUMINANCE_ALPHA: case LUMINANCE8_ALPHA8: f = F(RG8Unorm, 2, 2, 'n', GL_RG, GL_UNSIGNED_BYTE); f.swizzle = 2; return f;
        case GL_R16: return F(R16Unorm, 2, 1, 'n', GL_RED, GL_UNSIGNED_SHORT);
        case GL_RG16: return F(RG16Unorm, 4, 2, 'n', GL_RG, GL_UNSIGNED_SHORT);
        case GL_RGB16: f = F(RGBA16Unorm, 8, 4, 'n', GL_RGBA, GL_UNSIGNED_SHORT); f.opaque = true; return f;
        case GL_RGBA16: return F(RGBA16Unorm, 8, 4, 'n', GL_RGBA, GL_UNSIGNED_SHORT);
        case GL_RGBA8_SNORM: return F(RGBA8Snorm, 4, 4, 'n', GL_RGBA, GL_BYTE);
        case GL_R16F: return F(R16Float, 2, 1, 'h', GL_RED, GL_HALF_FLOAT);
        case GL_RG16F: return F(RG16Float, 4, 2, 'h', GL_RG, GL_HALF_FLOAT);
        case GL_RGB16F: f = F(RGBA16Float, 8, 4, 'h', GL_RGBA, GL_HALF_FLOAT); f.opaque = true; return f;
        case GL_RGBA16F: return F(RGBA16Float, 8, 4, 'h', GL_RGBA, GL_HALF_FLOAT);
        case GL_R32F: return F(R32Float, 4, 1, 'f', GL_RED, GL_FLOAT);
        case GL_RG32F: return F(RG32Float, 8, 2, 'f', GL_RG, GL_FLOAT);
        case GL_RGB32F: f = F(RGBA32Float, 16, 4, 'f', GL_RGBA, GL_FLOAT); f.opaque = true; return f;
        case GL_RGBA32F: return F(RGBA32Float, 16, 4, 'f', GL_RGBA, GL_FLOAT);
        case GL_R11F_G11F_B10F: return F(RG11B10Float, 4, 3, 'p', GL_RGB, GL_UNSIGNED_INT_10F_11F_11F_REV);
        case GL_RGB10_A2: return F(RGB10A2Unorm, 4, 4, 'p', GL_RGBA, GL_UNSIGNED_INT_2_10_10_10_REV);
        case GL_SRGB8_ALPHA8: case GL_SRGB8: return F(RGBA8Unorm_sRGB, 4, 4, 'n', GL_RGBA, GL_UNSIGNED_BYTE);
        case GL_R8I: return F(R8Sint, 1, 1, 'i', GL_RED_INTEGER, GL_BYTE);
        case GL_R8UI: return F(R8Uint, 1, 1, 'u', GL_RED_INTEGER, GL_UNSIGNED_BYTE);
        case GL_R16I: return F(R16Sint, 2, 1, 'i', GL_RED_INTEGER, GL_SHORT);
        case GL_R16UI: return F(R16Uint, 2, 1, 'u', GL_RED_INTEGER, GL_UNSIGNED_SHORT);
        case GL_R32I: return F(R32Sint, 4, 1, 'i', GL_RED_INTEGER, GL_INT);
        case GL_R32UI: return F(R32Uint, 4, 1, 'u', GL_RED_INTEGER, GL_UNSIGNED_INT);
        case GL_RG32UI: return F(RG32Uint, 8, 2, 'u', GL_RG_INTEGER, GL_UNSIGNED_INT);
        case GL_RGBA8UI: return F(RGBA8Uint, 4, 4, 'u', GL_RGBA_INTEGER, GL_UNSIGNED_BYTE);
        case GL_RGBA8I: return F(RGBA8Sint, 4, 4, 'i', GL_RGBA_INTEGER, GL_BYTE);
        case GL_RGBA16UI: return F(RGBA16Uint, 8, 4, 'u', GL_RGBA_INTEGER, GL_UNSIGNED_SHORT);
        case GL_RGBA16I: return F(RGBA16Sint, 8, 4, 'i', GL_RGBA_INTEGER, GL_SHORT);
        case GL_RGBA32UI: return F(RGBA32Uint, 16, 4, 'u', GL_RGBA_INTEGER, GL_UNSIGNED_INT);
        case GL_RGBA32I: return F(RGBA32Sint, 16, 4, 'i', GL_RGBA_INTEGER, GL_INT);
        case GL_DEPTH_STENCIL: case GL_DEPTH24_STENCIL8: case GL_DEPTH32F_STENCIL8:
            return F(Depth32Float_Stencil8, 4, 1, 's', GL_DEPTH_COMPONENT, GL_FLOAT);
        case GL_DEPTH_COMPONENT: case GL_DEPTH_COMPONENT16: case GL_DEPTH_COMPONENT24: case GL_DEPTH_COMPONENT32: case GL_DEPTH_COMPONENT32F:
            return F(Depth32Float, 4, 1, 'd', GL_DEPTH_COMPONENT, GL_FLOAT);
        case GL_RGB: case 3: case GL_RGB8: case GL_RGB5: case GL_RGB4: case GL_R3_G3_B2:
            f = F(RGBA8Unorm, 4, 4, 'n', GL_RGBA, GL_UNSIGNED_BYTE); f.opaque = true; return f;
        default: return F(RGBA8Unorm, 4, 4, 'n', GL_RGBA, GL_UNSIGNED_BYTE);
    }
    #undef F
}

static bool isCube(GLenum t) { return t == GL_TEXTURE_CUBE_MAP || (t >= GL_TEXTURE_CUBE_MAP_POSITIVE_X && t <= GL_TEXTURE_CUBE_MAP_NEGATIVE_Z); }
static int fullLevels(const Tex *t) {
    int m = std::max(std::max(t->w, t->h), t->target == GL_TEXTURE_3D ? t->d : 1), n = 1;
    while (m > 1) m >>= 1, n++;
    return n;
}
static void flushPend();

// Metal's texture is made when it is first needed: by then Minecraft has said how many levels it wants
static id<MTLTexture> metal(Tex *t) {
    if (!t || t->target == GL_TEXTURE_BUFFER || t->w < 1 || t->h < 1 || t->levels < 1) return nil;
    int want = std::min(t->levels, fullLevels(t));
    if (t->t && (int)t->t.mipmapLevelCount >= want) return t->t;
    MTLTextureDescriptor *d = [MTLTextureDescriptor new];
    d.textureType = t->target == GL_TEXTURE_CUBE_MAP ? MTLTextureTypeCube : t->target == GL_TEXTURE_3D ? MTLTextureType3D
                    : t->target == GL_TEXTURE_2D_ARRAY ? MTLTextureType2DArray : MTLTextureType2D;
    d.pixelFormat = t->f.pf;
    d.width = t->w;
    d.height = t->h;
    if (t->target == GL_TEXTURE_3D) d.depth = t->d;
    if (t->target == GL_TEXTURE_2D_ARRAY) d.arrayLength = t->d;
    d.mipmapLevelCount = want;
    d.storageMode = MTLStorageModePrivate;
    d.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
    id<MTLTexture> old = t->t, now = [dev newTextureWithDescriptor:d];
    if (!now) { LOG(@"no texture of %d x %d", t->w, t->h); return old; }
    if (old) {
        id<MTLBlitCommandEncoder> b = mainBlit();
        int slices = t->target == GL_TEXTURE_CUBE_MAP ? 6 : t->target == GL_TEXTURE_2D_ARRAY ? t->d : 1;
        for (int s = 0; s < slices; s++) for (int l = 0; l < (int)old.mipmapLevelCount; l++) {
            [b copyFromTexture:old sourceSlice:s sourceLevel:l toTexture:now destinationSlice:s destinationLevel:l sliceCount:1 levelCount:1];
        }
        drop(old);
        t->lastMain = cur;
    }
    t->t = now;
    if (t->view) drop(t->view);
    t->view = nil;
    return now;
}

static MTLTextureSwizzle swizzleOf(GLenum e) {
    switch (e) {
        case GL_RED: return MTLTextureSwizzleRed;
        case GL_GREEN: return MTLTextureSwizzleGreen;
        case GL_BLUE: return MTLTextureSwizzleBlue;
        case GL_ALPHA: return MTLTextureSwizzleAlpha;
        case GL_ONE: return MTLTextureSwizzleOne;
        default: return MTLTextureSwizzleZero;
    }
}

// What a shader sees
static id<MTLTexture> seen(Tex *t) {
    id<MTLTexture> m = metal(t);
    if (!m) return nil;
    if (t->view) return t->view;
    bool same = !t->f.swizzle && t->swizzle[0] == GL_RED && t->swizzle[1] == GL_GREEN && t->swizzle[2] == GL_BLUE && t->swizzle[3] == GL_ALPHA;
    int base = std::min(t->base, (int)m.mipmapLevelCount - 1);
    if (same && !base) return m;
    MTLTextureSwizzleChannels c = MTLTextureSwizzleChannelsDefault;
    if (!same) {
        MTLTextureSwizzle r = MTLTextureSwizzleRed, g = MTLTextureSwizzleGreen, one = MTLTextureSwizzleOne, zero = MTLTextureSwizzleZero;
        switch (t->f.swizzle) {
            case 1: c = MTLTextureSwizzleChannelsMake(r, r, r, one); break;
            case 2: c = MTLTextureSwizzleChannelsMake(r, r, r, g); break;
            case 3: c = MTLTextureSwizzleChannelsMake(r, r, r, r); break;
            case 4: c = MTLTextureSwizzleChannelsMake(zero, zero, zero, r); break;
            default: c = MTLTextureSwizzleChannelsMake(swizzleOf(t->swizzle[0]), swizzleOf(t->swizzle[1]), swizzleOf(t->swizzle[2]), swizzleOf(t->swizzle[3]));
        }
    }
    int slices = t->target == GL_TEXTURE_CUBE_MAP ? 6 : t->target == GL_TEXTURE_2D_ARRAY ? t->d : 1;
    t->view = [m newTextureViewWithPixelFormat:m.pixelFormat textureType:m.textureType levels:NSMakeRange(base, m.mipmapLevelCount - base)
                                        slices:NSMakeRange(0, slices) swizzle:c];
    return t->view ?: m;
}

static id<MTLSamplerState> samplerOf(const Params &p, const Tex *t) {
    int base = t ? t->base : 0, top = t && t->t ? (int)t->t.mipmapLevelCount - 1 : 0;
    bool mips = p.min != GL_NEAREST && p.min != GL_LINEAR && top > base;
    float maxLod = std::min(p.maxLod, (float)std::max(0, std::min(t ? t->maxLevel : 1000, top) - base)), minLod = std::max(0.f, std::min(p.minLod, maxLod));
    bool linear = p.min == GL_LINEAR || p.min == GL_LINEAR_MIPMAP_NEAREST || p.min == GL_LINEAR_MIPMAP_LINEAR, between = p.min == GL_NEAREST_MIPMAP_LINEAR || p.min == GL_LINEAR_MIPMAP_LINEAR;
    auto wrap = [](GLenum w) {
        switch (w) {
            case GL_REPEAT: return MTLSamplerAddressModeRepeat;
            case GL_MIRRORED_REPEAT: return MTLSamplerAddressModeMirrorRepeat;
            default: return MTLSamplerAddressModeClampToEdge;
        }
    };
    int aniso = std::max(1, std::min(16, (int)p.aniso));
    uint64_t key = linear | (p.mag == GL_LINEAR) << 1 | mips << 2 | between << 3 | (uint64_t)aniso << 4 | (uint64_t)wrap(p.wrap[0]) << 9 | (uint64_t)wrap(p.wrap[1]) << 12 | (uint64_t)wrap(p.wrap[2]) << 15
        | (uint64_t)(p.compare != GL_NONE ? p.func - GL_NEVER + 1 : 0) << 18 | (uint64_t)(maxLod * 64) << 24 | (uint64_t)(minLod * 64) << 40;
    static std::unordered_map<uint64_t, id<MTLSamplerState>> &all = *new std::unordered_map<uint64_t, id<MTLSamplerState>>;
    id<MTLSamplerState> __strong &s = all[key];
    if (s) return s;
    MTLSamplerDescriptor *d = [MTLSamplerDescriptor new];
    d.minFilter = linear ? MTLSamplerMinMagFilterLinear : MTLSamplerMinMagFilterNearest;
    d.magFilter = p.mag == GL_LINEAR ? MTLSamplerMinMagFilterLinear : MTLSamplerMinMagFilterNearest;
    d.mipFilter = !mips ? MTLSamplerMipFilterNotMipmapped : between ? MTLSamplerMipFilterLinear : MTLSamplerMipFilterNearest;
    d.sAddressMode = wrap(p.wrap[0]);
    d.tAddressMode = wrap(p.wrap[1]);
    d.rAddressMode = wrap(p.wrap[2]);
    d.maxAnisotropy = aniso;
    d.lodMinClamp = minLod;
    d.lodMaxClamp = mips ? maxLod : 0;
    if (p.compare != GL_NONE) d.compareFunction = (MTLCompareFunction)(p.func - GL_NEVER);
    return s = [dev newSamplerStateWithDescriptor:d];
}

static GLenum plainTarget(GLenum t) { return isCube(t) ? (GLenum)GL_TEXTURE_CUBE_MAP : t == GL_TEXTURE_1D ? (GLenum)GL_TEXTURE_2D : t; }
// Classic loads pictures while it records a list. Binding one is only noted down then, but the picture itself is given at
// once: it belongs to the texture the list has bound, not to the one that is bound outside of it
static Tex *listTex;
static Tex *bound(GLenum target) {
    target = plainTarget(target);
    if (recording == COMPILE && listTex && listTex->target == target) return listTex;
    auto it = S.tex[S.unit].find(target);
    GLuint n = it == S.tex[S.unit].end() ? 0 : it->second;
    if (n) return find(texs, n);
    // Texture 0 is one like any other
    static std::map<GLenum, Tex *> &zero = *new std::map<GLenum, Tex *>;
    Tex *&t = zero[target];
    if (!t) t = new Tex, t->target = target;
    return t;
}

// A texture goes away or gets another size: what is still waiting to be drawn into it comes first
static void settle(Tex *t) {
    auto holds = [&](const Attachment *color, const Attachment &depth, const Attachment &stencil) {
        for (int i = 0; i < COLORS; i++) if (color[i].t == t) return true;
        return depth.t == t || stencil.t == t;
    };
    if (pend.on && holds(pend.color, pend.depth, pend.stencil)) flushPend(), endRender();
    if (holds(P.color, P.depth, P.stencil)) {
        endRender();
        P = {};
    }
}

static void letGo(Tex *t) {
    if (!t || --t->refs) return;
    settle(t);
    drop(t->t);
    drop(t->view);
    delete t;
}

void glGenTextures(GLsizei n, GLuint *out) { for (int i = 0; i < n; i++) texs[out[i] = nextName++] = nullptr; }
void glDeleteTextures(GLsizei n, const GLuint *names) {
    for (int i = 0; i < n; i++) {
        auto it = names[i] ? texs.find(names[i]) : texs.end();
        if (it == texs.end()) continue;
        Tex *t = it->second;
        texs.erase(it);
        for (auto &u : S.tex) for (auto &b : u) if (b.second == names[i]) b.second = 0;
        letGo(t);
    }
}
GLboolean glIsTexture(GLuint n) { return n && find(texs, n); }
void glActiveTexture(GLenum t) { REC(glActiveTexture(t)) S.unit = std::min<int>(t - GL_TEXTURE0, UNITS - 1); }
void glBindTexture(GLenum target, GLuint n) {
    if (n) {
        Tex *&t = texs[n];
        if (!t) t = new Tex, t->name = n, t->target = plainTarget(target);
        nextName = std::max(nextName, n + 1);
        if (recording) listTex = t;
    }
    REC(glBindTexture(target, n))
    S.tex[S.unit][plainTarget(target)] = n;
}

static void setParam(Params &p, GLenum what, float f) {
    GLenum e = (GLenum)f;
    switch (what) {
        case GL_TEXTURE_MIN_FILTER: p.min = e; break;
        case GL_TEXTURE_MAG_FILTER: p.mag = e; break;
        case GL_TEXTURE_WRAP_S: p.wrap[0] = e; break;
        case GL_TEXTURE_WRAP_T: p.wrap[1] = e; break;
        case GL_TEXTURE_WRAP_R: p.wrap[2] = e; break;
        case GL_TEXTURE_COMPARE_MODE: p.compare = e; break;
        case GL_TEXTURE_COMPARE_FUNC: p.func = e; break;
        case GL_TEXTURE_MIN_LOD: p.minLod = f; break;
        case GL_TEXTURE_MAX_LOD: p.maxLod = f; break;
        case GL_TEXTURE_MAX_ANISOTROPY: p.aniso = f; break;
    }
}
static void texParam(Tex *t, GLenum what, float f) {
    if (!t) return;
    t->sampler = nil;
    int i = what - GL_TEXTURE_SWIZZLE_R;
    if (what == GL_TEXTURE_BASE_LEVEL) t->base = (int)f;
    else if (what == GL_TEXTURE_MAX_LEVEL) t->maxLevel = (int)f;
    else if (i >= 0 && i < 4) t->swizzle[i] = (GLenum)f;
    else return setParam(t->p, what, f);
    if (what != GL_TEXTURE_MAX_LEVEL && t->view) drop(t->view), t->view = nil;
}
void glTexParameteri(GLenum target, GLenum what, GLint v) { texParam(bound(target), what, (float)v); }
void glTexParameterf(GLenum target, GLenum what, GLfloat v) { texParam(bound(target), what, v); }
void glTexParameteriv(GLenum target, GLenum what, const GLint *v) {
    if (what == GL_TEXTURE_SWIZZLE_RGBA) for (int i = 0; i < 4; i++) texParam(bound(target), GL_TEXTURE_SWIZZLE_R + i, (float)v[i]);
    else if (what != GL_TEXTURE_BORDER_COLOR) texParam(bound(target), what, (float)v[0]);
}
void glTexParameterfv(GLenum target, GLenum what, const GLfloat *v) { if (what != GL_TEXTURE_BORDER_COLOR) texParam(bound(target), what, v[0]); }
void glGetTexParameteriv(GLenum target, GLenum what, GLint *out) {
    Tex *t = bound(target);
    switch (what) {
        case GL_TEXTURE_MIN_FILTER: *out = t->p.min; break;
        case GL_TEXTURE_MAG_FILTER: *out = t->p.mag; break;
        case GL_TEXTURE_WRAP_S: *out = t->p.wrap[0]; break;
        case GL_TEXTURE_WRAP_T: *out = t->p.wrap[1]; break;
        case GL_TEXTURE_WRAP_R: *out = t->p.wrap[2]; break;
        case GL_TEXTURE_BASE_LEVEL: *out = t->base; break;
        case GL_TEXTURE_MAX_LEVEL: *out = t->maxLevel; break;
        default: *out = 0;
    }
}
void glGetTexParameterfv(GLenum target, GLenum what, GLfloat *out) { GLint v = 0; glGetTexParameteriv(target, what, &v); *out = (float)v; }

void glGenSamplers(GLsizei n, GLuint *out) { for (int i = 0; i < n; i++) samps[out[i] = nextName++] = new Samp; }
void glDeleteSamplers(GLsizei n, const GLuint *names) {
    for (int i = 0; i < n; i++) if (Samp *s = find(samps, names[i])) {
        for (auto &u : S.samp) if (u == names[i]) u = 0;
        samps.erase(names[i]);
        delete s;
    }
}
void glBindSampler(GLuint unit, GLuint n) { if (unit < UNITS) S.samp[unit] = n; }
void glSamplerParameteri(GLuint n, GLenum what, GLint v) { if (Samp *s = find(samps, n)) setParam(s->p, what, (float)v); }
void glSamplerParameterf(GLuint n, GLenum what, GLfloat v) { if (Samp *s = find(samps, n)) setParam(s->p, what, v); }
void glSamplerParameteriv(GLuint n, GLenum what, const GLint *v) { if (what != GL_TEXTURE_BORDER_COLOR) glSamplerParameteri(n, what, v[0]); }
void glSamplerParameterfv(GLuint n, GLenum what, const GLfloat *v) { if (what != GL_TEXTURE_BORDER_COLOR) glSamplerParameterf(n, what, v[0]); }

// ---- pixels

static float halfToFloat(uint16_t h) {
    uint32_t s = (h & 0x8000u) << 16, e = h >> 10 & 31, m = h & 1023, v;
    if (!e) {
        float f = m / 16777216.f;
        return s ? -f : f;
    }
    v = s | (e == 31 ? 0x7f800000u | m << 13 : (e + 112) << 23 | m << 13);
    float f;
    memcpy(&f, &v, 4);
    return f;
}
static uint16_t floatToHalf(float f) {
    uint32_t v;
    memcpy(&v, &f, 4);
    uint32_t s = v >> 16 & 0x8000;
    int e = (int)(v >> 23 & 255) - 112;
    uint32_t m = v & 0x7fffff;
    if (e >= 31) return s | 0x7c00 | ((v & 0x7fffffff) > 0x7f800000 ? 1 : 0);
    if (e <= 0) return e < -10 ? s : s | (m | 0x800000) >> (14 - e);
    return s | e << 10 | m >> 13;
}
static int channelsOf(GLenum f) {
    switch (f) {
        case GL_RED: case GL_GREEN: case GL_BLUE: case GL_ALPHA: case GL_RED_INTEGER: case GL_DEPTH_COMPONENT: case LUMINANCE: case GL_STENCIL_INDEX: return 1;
        case GL_RG: case GL_RG_INTEGER: case LUMINANCE_ALPHA: return 2;
        case GL_RGB: case GL_BGR: case GL_RGB_INTEGER: return 3;
        default: return 4;
    }
}
static int pixelBytes(GLenum f, GLenum t) {
    int n = channelsOf(f);
    switch (t) {
        case GL_UNSIGNED_BYTE: case GL_BYTE: return n;
        case GL_UNSIGNED_SHORT: case GL_SHORT: case GL_HALF_FLOAT: return n * 2;
        case GL_UNSIGNED_INT: case GL_INT: case GL_FLOAT: return n * 4;
        case GL_UNSIGNED_SHORT_5_6_5: case GL_UNSIGNED_SHORT_5_6_5_REV: case GL_UNSIGNED_SHORT_4_4_4_4: case GL_UNSIGNED_SHORT_4_4_4_4_REV: case GL_UNSIGNED_SHORT_5_5_5_1: case GL_UNSIGNED_SHORT_1_5_5_5_REV: return 2;
        case GL_FLOAT_32_UNSIGNED_INT_24_8_REV: return 8;
        default: return 4;
    }
}
static bool bgr(GLenum f) { return f == GL_BGRA || f == GL_BGR || f == GL_BGRA_INTEGER; }

// One pixel as four numbers, and back
static void load(const uint8_t *s, GLenum f, GLenum t, float *v) {
    int n = channelsOf(f);
    v[0] = v[1] = v[2] = 0;
    v[3] = 1;
    if (t == GL_UNSIGNED_INT_8_8_8_8) { uint8_t b[4] = {s[3], s[2], s[1], s[0]}; for (int i = 0; i < 4; i++) v[i] = b[i] / 255.f; }
    else if (t == GL_UNSIGNED_INT_8_8_8_8_REV) for (int i = 0; i < 4; i++) v[i] = s[i] / 255.f;
    else if (t == GL_UNSIGNED_INT_2_10_10_10_REV) { uint32_t x; memcpy(&x, s, 4); v[0] = (x & 1023) / 1023.f; v[1] = (x >> 10 & 1023) / 1023.f; v[2] = (x >> 20 & 1023) / 1023.f; v[3] = (x >> 30) / 3.f; }
    else if (t == GL_UNSIGNED_SHORT_5_6_5) { uint16_t x; memcpy(&x, s, 2); v[0] = (x >> 11) / 31.f; v[1] = (x >> 5 & 63) / 63.f; v[2] = (x & 31) / 31.f; }
    else for (int i = 0; i < n; i++) switch (t) {
        case GL_BYTE: v[i] = std::max(-1.f, (int8_t)s[i] / 127.f); break;
        case GL_UNSIGNED_SHORT: { uint16_t x; memcpy(&x, s + i * 2, 2); v[i] = x / 65535.f; break; }
        case GL_SHORT: { int16_t x; memcpy(&x, s + i * 2, 2); v[i] = std::max(-1.f, x / 32767.f); break; }
        case GL_HALF_FLOAT: { uint16_t x; memcpy(&x, s + i * 2, 2); v[i] = halfToFloat(x); break; }
        case GL_FLOAT: memcpy(v + i, s + i * 4, 4); break;
        case GL_UNSIGNED_INT: { uint32_t x; memcpy(&x, s + i * 4, 4); v[i] = (float)(x / 4294967295.0); break; }
        default: v[i] = s[i] / 255.f;
    }
    if (bgr(f)) std::swap(v[0], v[2]);
    if (f == LUMINANCE) v[1] = v[2] = v[0];
    if (f == LUMINANCE_ALPHA) v[3] = v[1], v[1] = v[2] = v[0];
    if (f == GL_ALPHA) v[3] = v[0], v[0] = 0;
}
static void store(uint8_t *d, GLenum f, GLenum t, const float *in) {
    float v[4] = {in[0], in[1], in[2], in[3]};
    int n = channelsOf(f);
    if (bgr(f)) std::swap(v[0], v[2]);
    if (f == GL_ALPHA) v[0] = v[3];
    if (f == GL_GREEN) v[0] = v[1];
    if (f == GL_BLUE) v[0] = v[2];
    if (f == LUMINANCE_ALPHA) v[1] = v[3];
    auto one = [](float x) { return x < 0 ? 0.f : x > 1 ? 1.f : x; };
    if (t == GL_UNSIGNED_INT_8_8_8_8) for (int i = 0; i < 4; i++) d[3 - i] = (uint8_t)lroundf(one(v[i]) * 255);
    else if (t == GL_UNSIGNED_INT_8_8_8_8_REV) for (int i = 0; i < 4; i++) d[i] = (uint8_t)lroundf(one(v[i]) * 255);
    else if (t == GL_UNSIGNED_INT_2_10_10_10_REV) { uint32_t x = (uint32_t)lroundf(one(v[0]) * 1023) | (uint32_t)lroundf(one(v[1]) * 1023) << 10 | (uint32_t)lroundf(one(v[2]) * 1023) << 20 | (uint32_t)lroundf(one(v[3]) * 3) << 30; memcpy(d, &x, 4); }
    else for (int i = 0; i < n; i++) switch (t) {
        case GL_BYTE: d[i] = (uint8_t)(int8_t)lroundf(std::max(-1.f, std::min(1.f, v[i])) * 127); break;
        case GL_UNSIGNED_SHORT: { uint16_t x = (uint16_t)lroundf(one(v[i]) * 65535); memcpy(d + i * 2, &x, 2); break; }
        case GL_HALF_FLOAT: { uint16_t x = floatToHalf(v[i]); memcpy(d + i * 2, &x, 2); break; }
        case GL_FLOAT: memcpy(d + i * 4, v + i, 4); break;
        case GL_UNSIGNED_INT: { uint32_t x = (uint32_t)(one(v[i]) * 4294967295.0); memcpy(d + i * 4, &x, 4); break; }
        default: d[i] = (uint8_t)lroundf(one(v[i]) * 255);
    }
}

static bool same(GLenum f, GLenum t, const Format &to) {
    if (t == GL_UNSIGNED_INT_8_8_8_8_REV) t = GL_UNSIGNED_BYTE;
    if (to.swizzle && channelsOf(f) == to.channels && t == to.type) return true;
    if (f == LUMINANCE) f = GL_RED;
    return t == to.type && f == to.format;
}

// Rows of pixels from one form into another
static void convert(const uint8_t *s, int64_t srow, GLenum sf, GLenum st, uint8_t *d, int64_t drow, GLenum df, GLenum dt, int w, int h, bool opaque) {
    int sb = pixelBytes(sf, st), db = pixelBytes(df, dt);
    bool bytes = (st == GL_UNSIGNED_BYTE || st == GL_UNSIGNED_INT_8_8_8_8_REV) && (dt == GL_UNSIGNED_BYTE || dt == GL_UNSIGNED_INT_8_8_8_8_REV)
        && (sf == GL_RGBA || sf == GL_BGRA || sf == GL_RGB || sf == GL_BGR) && (df == GL_RGBA || df == GL_BGRA || df == GL_RGB || df == GL_BGR);
    int r = bgr(sf) != bgr(df) ? 2 : 0, b = 2 - r;
    for (int y = 0; y < h; y++, s += srow, d += drow) {
        const uint8_t *a = s;
        uint8_t *c = d;
        if (bytes) {
            for (int x = 0; x < w; x++, a += sb, c += db) {
                c[0] = a[r], c[1] = a[1], c[2] = a[b];
                if (db == 4) c[3] = sb == 4 && !opaque ? a[3] : 255;
            }
            continue;
        }
        for (int x = 0; x < w; x++, a += sb, c += db) {
            float v[4];
            load(a, sf, st, v);
            if (opaque) v[3] = 1;
            store(c, df, dt, v);
        }
    }
}

static void upload(Tex *t, int slice, int level, int x, int y, int z, int w, int h, int d, GLenum format, GLenum type, const void *data) {
    Buf *u = S.unpack ? find(bufs, S.unpack) : nullptr;
    if ((!data && !u) || w < 1 || h < 1 || d < 1) return;
    const uint8_t *src = (const uint8_t *)data;
    if (u) {
        if (u->gpuWrite > completed.load()) waitFor(u->gpuWrite);
        src = u->p + (uintptr_t)data;
    }
    if (t->f.kind == 'd' || t->f.kind == 's') { static bool said; if (!said) said = true, LOG(@"depth from memory is not made"); return; }
    id<MTLTexture> m = metal(t);
    if (!m || level >= (int)m.mipmapLevelCount) return;
    int lw = std::max(1, t->w >> level), lh = std::max(1, t->h >> level);
    if (x < 0 || y < 0 || x + w > lw || y + h > lh) return fail(GL_INVALID_VALUE);
    int pb = pixelBytes(format, type), row = S.upRow ? S.upRow : w;
    int64_t srow = ((int64_t)row * pb + S.upAlign - 1) / S.upAlign * S.upAlign, simage = srow * (S.upHeight ? S.upHeight : h);
    src += S.upSkipImages * simage + S.upSkipRows * srow + (int64_t)S.upSkipPixels * pb;
    int64_t drow = (int64_t)w * t->f.bytes;
    Room r = room(drow * h * d);
    bool plain = same(format, type, t->f);
    for (int k = 0; k < d; k++) {
        uint8_t *to = r.p + drow * h * k;
        const uint8_t *from = src + simage * k;
        if (plain) for (int i = 0; i < h; i++) memcpy(to + drow * i, from + srow * i, drow);
        else convert(from, srow, format, type, to, drow, t->f.format, t->f.type, w, h, t->f.opaque);
    }
    if (pack && !level && t->f.bytes == 4 && t->f.kind == 'n' && t->target == GL_TEXTURE_2D) packCells(t, x, y, w, h, r.p, drow);
    id<MTLBlitCommandEncoder> b = uploadBlit(t->lastMain);
    bool volume = t->target == GL_TEXTURE_3D;
    for (int k = 0; k < (volume ? 1 : d); k++) {
        [b copyFromBuffer:r.b sourceOffset:r.off + drow * h * k sourceBytesPerRow:drow sourceBytesPerImage:drow * h sourceSize:MTLSizeMake(w, h, volume ? d : 1)
                toTexture:m destinationSlice:volume ? 0 : slice + k destinationLevel:level destinationOrigin:MTLOriginMake(x, y, volume ? z : 0)];
    }
    relieve();
}

static void define(GLenum target, Tex *t, int level, GLenum internal, int w, int h, int d, GLenum format, GLenum type) {
    if (level == 0 && (t->w != w || t->h != h || t->d != d || t->internal != internal)) {
        settle(t);
        if (t->t) drop(t->t), t->t = nil;
        if (t->view) drop(t->view), t->view = nil;
        t->w = w, t->h = h, t->d = d;
        t->internal = internal;
        t->f = formatOf(internal, format, type);
        t->levels = 1;
        t->sampler = nil;
        t->lastMain = 0;
    } else if (level >= t->levels && w > 0 && h > 0) {
        t->levels = level + 1;
        t->sampler = nil;
    }
}

static int proxyW, proxyH;
void glTexImage2D(GLenum target, GLint level, GLint internal, GLsizei w, GLsizei h, GLint, GLenum format, GLenum type, const void *data) {
    if (target == GL_PROXY_TEXTURE_2D) { proxyW = w > 16384 || h > 16384 ? 0 : w; proxyH = proxyW ? h : 0; return; }
    Tex *t = bound(target);
    if (!t || w > 16384 || h > 16384) return fail(GL_INVALID_VALUE);
    define(target, t, level, internal, w, h, 1, format, type);
    upload(t, isCube(target) ? target - GL_TEXTURE_CUBE_MAP_POSITIVE_X : 0, level, 0, 0, 0, w, h, 1, format, type, data);
}
void glTexImage1D(GLenum, GLint level, GLint internal, GLsizei w, GLint b, GLenum format, GLenum type, const void *data) { glTexImage2D(GL_TEXTURE_2D, level, internal, w, 1, b, format, type, data); }
void glTexImage3D(GLenum target, GLint level, GLint internal, GLsizei w, GLsizei h, GLsizei d, GLint, GLenum format, GLenum type, const void *data) {
    Tex *t = bound(target);
    if (!t) return;
    define(target, t, level, internal, w, h, d, format, type);
    upload(t, 0, level, 0, 0, 0, w, h, d, format, type, data);
}
void glTexStorage2D(GLenum target, GLsizei levels, GLenum internal, GLsizei w, GLsizei h) {
    Tex *t = bound(target);
    if (!t) return;
    define(target, t, 0, internal, w, h, 1, 0, 0);
    t->levels = levels;
}
void glTexSubImage2D(GLenum target, GLint level, GLint x, GLint y, GLsizei w, GLsizei h, GLenum format, GLenum type, const void *data) {
    Tex *t = bound(target);
    if (t) upload(t, isCube(target) ? target - GL_TEXTURE_CUBE_MAP_POSITIVE_X : 0, level, x, y, 0, w, h, 1, format, type, data);
}
void glTexSubImage1D(GLenum, GLint level, GLint x, GLsizei w, GLenum format, GLenum type, const void *data) { glTexSubImage2D(GL_TEXTURE_2D, level, x, 0, w, 1, format, type, data); }
void glTexSubImage3D(GLenum target, GLint level, GLint x, GLint y, GLint z, GLsizei w, GLsizei h, GLsizei d, GLenum format, GLenum type, const void *data) {
    Tex *t = bound(target);
    if (t) upload(t, target == GL_TEXTURE_3D ? 0 : z, level, x, y, z, w, h, d, format, type, data);
}
void glGenerateMipmap(GLenum target) {
    Tex *t = bound(target);
    if (!t || t->w < 1) return;
    t->levels = std::min(fullLevels(t), std::max(1, t->maxLevel + 1));
    t->sampler = nil;
    id<MTLTexture> m = metal(t);
    if (m.mipmapLevelCount > 1 && t->f.kind != 'd' && t->f.kind != 's' && t->f.kind != 'i' && t->f.kind != 'u') {
        [mainBlit() generateMipmapsForTexture:m];
        t->lastMain = cur;
    }
}
void glTexBuffer(GLenum target, GLenum internal, GLuint n) {
    Tex *t = bound(target);
    if (!t) return;
    t->internal = internal;
    t->f = formatOf(internal, 0, 0);
    t->buffer = n ? find(bufs, n) : nullptr;
    drop(t->view);
    t->view = nil;
}
// A buffer that a shader reads like a texture
static id<MTLTexture> texels(Tex *t) {
    Buf *b = t->buffer;
    if (!b || !b->b) return nil;
    if (t->view && t->viewOf == b->b && t->viewSize == b->size) return t->view;
    MTLTextureDescriptor *d = [MTLTextureDescriptor textureBufferDescriptorWithPixelFormat:t->f.pf width:std::max<uint64_t>(1, b->size / t->f.bytes)
                                                                           resourceOptions:MTLResourceStorageModeShared usage:MTLTextureUsageShaderRead];
    drop(t->view);
    t->view = [b->b newTextureWithDescriptor:d offset:0 bytesPerRow:std::min<uint64_t>(b->cap, (b->size + 255) & ~255ull)];
    t->viewOf = b->b;
    t->viewSize = b->size;
    return t->view;
}
void glGetTexLevelParameteriv(GLenum target, GLint level, GLenum what, GLint *out) {
    if (target == GL_PROXY_TEXTURE_2D) { *out = what == GL_TEXTURE_WIDTH ? proxyW : what == GL_TEXTURE_HEIGHT ? proxyH : 0; return; }
    Tex *t = bound(target);
    bool there = t && level < t->levels;
    switch (what) {
        case GL_TEXTURE_WIDTH: *out = there ? std::max(1, t->w >> level) : 0; break;
        case GL_TEXTURE_HEIGHT: *out = there ? std::max(1, t->h >> level) : 0; break;
        case GL_TEXTURE_DEPTH: *out = there ? t->d : 0; break;
        case GL_TEXTURE_INTERNAL_FORMAT: *out = there ? t->internal : GL_RGBA; break;
        default: *out = 0;
    }
}

// ---- framebuffers

static Attachment *attachmentOf(Fbo *f, GLenum a) {
    if (a >= GL_COLOR_ATTACHMENT0 && a < GL_COLOR_ATTACHMENT0 + COLORS) return &f->color[a - GL_COLOR_ATTACHMENT0];
    return a == GL_STENCIL_ATTACHMENT ? &f->stencil : &f->depth;
}
static void attach(GLenum target, GLenum a, Tex *t, int level, int slice) {
    // OptiFine for 1.7.10 asks for place 0, too. That is nothing in OpenGL
    if ((a < GL_COLOR_ATTACHMENT0 || a >= GL_COLOR_ATTACHMENT0 + COLORS) && a != GL_DEPTH_ATTACHMENT && a != GL_STENCIL_ATTACHMENT && a != GL_DEPTH_STENCIL_ATTACHMENT) return fail(GL_INVALID_ENUM);
    GLuint n = target == GL_READ_FRAMEBUFFER ? S.readFbo : S.drawFbo;
    Fbo *f = n ? find(fbos, n) : nullptr;
    if (!f) return fail(GL_INVALID_OPERATION);
    for (int i = 0; i < (a == GL_DEPTH_STENCIL_ATTACHMENT ? 2 : 1); i++) {
        Attachment *p = i ? &f->stencil : attachmentOf(f, a);
        if (t) t->refs++;
        letGo(p->t);
        *p = {t, level, slice};
    }
}
void glGenFramebuffers(GLsizei n, GLuint *out) { for (int i = 0; i < n; i++) fbos[out[i] = nextName++] = new Fbo; }
void glDeleteFramebuffers(GLsizei n, const GLuint *names) {
    for (int i = 0; i < n; i++) {
        Fbo *f = names[i] ? find(fbos, names[i]) : nullptr;
        if (!f) continue;
        flushPend();
        if (S.drawFbo == names[i]) S.drawFbo = 0;
        if (S.readFbo == names[i]) S.readFbo = 0;
        for (auto &c : f->color) letGo(c.t);
        letGo(f->depth.t);
        letGo(f->stencil.t);
        fbos.erase(names[i]);
        delete f;
    }
}
GLboolean glIsFramebuffer(GLuint n) { return n && find(fbos, n); }
void glBindFramebuffer(GLenum target, GLuint n) {
    if (n && !find(fbos, n)) { fbos[n] = new Fbo; nextName = std::max(nextName, n + 1); }
    if (target != GL_READ_FRAMEBUFFER) S.drawFbo = n;
    if (target != GL_DRAW_FRAMEBUFFER) S.readFbo = n;
}
void glFramebufferTexture2D(GLenum target, GLenum a, GLenum kind, GLuint n, GLint level) {
    attach(target, a, n ? find(texs, n) : nullptr, level, isCube(kind) ? kind - GL_TEXTURE_CUBE_MAP_POSITIVE_X : 0);
}
void glFramebufferTexture(GLenum target, GLenum a, GLuint n, GLint level) { attach(target, a, n ? find(texs, n) : nullptr, level, 0); }
void glFramebufferTextureLayer(GLenum target, GLenum a, GLuint n, GLint level, GLint slice) { attach(target, a, n ? find(texs, n) : nullptr, level, slice); }
void glFramebufferRenderbuffer(GLenum target, GLenum a, GLenum, GLuint n) { attach(target, a, n ? find(rbos, n) : nullptr, 0, 0); }
GLenum glCheckFramebufferStatus(GLenum target) {
    Fbo *f = fboOf(target == GL_READ_FRAMEBUFFER ? S.readFbo : S.drawFbo);
    bool any = f->depth.t || f->stencil.t;
    for (auto &c : f->color) any |= c.t != nullptr;
    return any ? GL_FRAMEBUFFER_COMPLETE : GL_FRAMEBUFFER_INCOMPLETE_MISSING_ATTACHMENT;
}
void glDrawBuffers(GLsizei n, const GLenum *b) {
    Fbo *f = fboOf(S.drawFbo);
    if (f == backFbo) return;
    for (int i = 0; i < COLORS; i++) f->draw[i] = i < n ? b[i] : GL_NONE;
}
void glDrawBuffer(GLenum b) { glDrawBuffers(1, &b); }
void glReadBuffer(GLenum b) { Fbo *f = fboOf(S.readFbo); if (f != backFbo) f->read = b; }
void glGetFramebufferAttachmentParameteriv(GLenum target, GLenum a, GLenum what, GLint *out) {
    Fbo *f = fboOf(target == GL_READ_FRAMEBUFFER ? S.readFbo : S.drawFbo);
    Tex *t = attachmentOf(f, a)->t;
    switch (what) {
        case GL_FRAMEBUFFER_ATTACHMENT_OBJECT_TYPE: *out = t ? t->name ? GL_TEXTURE : GL_RENDERBUFFER : GL_NONE; break;
        case GL_FRAMEBUFFER_ATTACHMENT_OBJECT_NAME: *out = t ? t->name : 0; break;
        case GL_FRAMEBUFFER_ATTACHMENT_DEPTH_SIZE: *out = f->depth.t ? 24 : 0; break;
        case GL_FRAMEBUFFER_ATTACHMENT_STENCIL_SIZE: *out = f->stencil.t && f->stencil.t->f.kind == 's' ? 8 : 0; break;
        default: *out = 8;
    }
}
void glGenRenderbuffers(GLsizei n, GLuint *out) { for (int i = 0; i < n; i++) { Tex *t = new Tex; t->target = GL_TEXTURE_2D; rbos[out[i] = nextName++] = t; } }
void glDeleteRenderbuffers(GLsizei n, const GLuint *names) {
    for (int i = 0; i < n; i++) if (Tex *t = names[i] ? find(rbos, names[i]) : nullptr) {
        rbos.erase(names[i]);
        if (S.rbo == names[i]) S.rbo = 0;
        letGo(t);
    }
}
GLboolean glIsRenderbuffer(GLuint n) { return n && find(rbos, n); }
void glBindRenderbuffer(GLenum, GLuint n) { S.rbo = n; }
void glRenderbufferStorage(GLenum, GLenum internal, GLsizei w, GLsizei h) { if (Tex *t = find(rbos, S.rbo)) define(GL_TEXTURE_2D, t, 0, internal, w, h, 1, 0, 0); }
void glRenderbufferStorageMultisample(GLenum a, GLsizei, GLenum internal, GLsizei w, GLsizei h) { glRenderbufferStorage(a, internal, w, h); }

// ---------------------------------------------------------------- render passes

// OptiFine for 1.7.10 hangs a colour picture in as the depth: OpenGL leaves it out, Metal would end the game
static bool deep(const Attachment &a) {
    if (!a.t) return false;
    if (a.t->f.kind == 'd' || a.t->f.kind == 's') return true;
    static int told;
    if (told++ < 3) LOG(@"picture %u (%d x %d, format %d) is no depth picture", a.t->name, a.t->w, a.t->h, (int)a.t->f.pf);
    return false;
}
static void targetsNow(Pass &p) {
    Fbo *f = fboOf(S.drawFbo);
    if (packInto && f == packFrom && !packInside) f = packInto;
    p = {};
    p.w = p.h = 16384;
    auto fits = [&](const Attachment &a) {
        if (!a.t || !metal(a.t)) return false;
        p.w = std::min(p.w, std::max(1, a.t->w >> a.level));
        p.h = std::min(p.h, std::max(1, a.t->h >> a.level));
        return true;
    };
    for (int i = 0; i < COLORS; i++) {
        GLenum d = f == backFbo ? (i ? GL_NONE : GL_COLOR_ATTACHMENT0) : f->draw[i];
        if (d < GL_COLOR_ATTACHMENT0 || d >= GL_COLOR_ATTACHMENT0 + COLORS) continue;
        const Attachment &a = f->color[d - GL_COLOR_ATTACHMENT0];
        if (!fits(a)) continue;
        p.color[i] = a;
        p.fcolor[i] = a.t->f.pf;
        p.opaque[i] = a.t->f.opaque;
    }
    if (deep(f->depth) && fits(f->depth)) p.depth = f->depth, p.fdepth = f->depth.t->f.pf;
    if (f->stencil.t && f->stencil.t->f.kind == 's' && fits(f->stencil)) p.stencil = f->stencil, p.fstencil = f->stencil.t->f.pf;
}
static bool sameTargets(const Attachment *color, const Attachment &depth, const Attachment &stencil, const Pass &p) {
    for (int i = 0; i < COLORS; i++) if (!(color[i] == p.color[i])) return false;
    return depth == p.depth && stencil == p.stencil;
}

static void startPass(const Pass &p, GLbitfield clear) {
    endRender();
    endBlit();
    MTLRenderPassDescriptor *d = [MTLRenderPassDescriptor renderPassDescriptor];
    auto put = [&](MTLRenderPassAttachmentDescriptor *a, const Attachment &from, bool c) {
        a.texture = from.t->t;
        a.level = from.level;
        if (from.t->target == GL_TEXTURE_3D) a.depthPlane = from.slice;
        else a.slice = from.slice;
        a.loadAction = c ? MTLLoadActionClear : MTLLoadActionLoad;
        a.storeAction = MTLStoreActionStore;
        from.t->lastMain = cur;
    };
    for (int i = 0; i < COLORS; i++) if (p.color[i].t) {
        put(d.colorAttachments[i], p.color[i], clear & GL_COLOR_BUFFER_BIT);
        d.colorAttachments[i].clearColor = MTLClearColorMake(pend.c[0], pend.c[1], pend.c[2], p.opaque[i] ? 1 : pend.c[3]);
    }
    if (p.depth.t) put(d.depthAttachment, p.depth, clear & GL_DEPTH_BUFFER_BIT), d.depthAttachment.clearDepth = pend.d;
    if (p.stencil.t) put(d.stencilAttachment, p.stencil, clear & GL_STENCIL_BUFFER_BIT), d.stencilAttachment.clearStencil = pend.s;
    enc = [mainCommands() renderCommandEncoderWithDescriptor:d];
    P = p;
    memset((void *)&A, 0, sizeof A);
    A.first = true;
}

static void flushPend() {
    if (!pend.on) return;
    pend.on = false;
    Pass p;
    p.w = p.h = 16384;
    for (int i = 0; i < COLORS; i++) if (pend.color[i].t && metal(pend.color[i].t)) {
        p.color[i] = pend.color[i];
        p.fcolor[i] = p.color[i].t->f.pf;
        p.opaque[i] = p.color[i].t->f.opaque;
        p.w = std::max(1, p.color[i].t->w >> p.color[i].level), p.h = std::max(1, p.color[i].t->h >> p.color[i].level);
    }
    if (deep(pend.depth) && metal(pend.depth.t)) p.depth = pend.depth, p.fdepth = p.depth.t->f.pf;
    if (pend.stencil.t && metal(pend.stencil.t)) p.stencil = pend.stencil, p.fstencil = p.stencil.t->f.pf;
    startPass(p, pend.bits);
}

static bool beginPass() {
    static Pass p;
    targetsNow(p);
    if (p.w == 16384 && p.h == 16384 && !p.depth.t) {
        bool any = false;
        for (auto &c : p.color) any |= c.t != nullptr;
        if (!any) return false;
    }
    if (pend.on) {
        if (!sameTargets(pend.color, pend.depth, pend.stencil, p)) flushPend();
        else { pend.on = false; startPass(p, pend.bits); return true; }
    }
    if (enc && sameTargets(P.color, P.depth, P.stencil, p)) return true;
    startPass(p, 0);
    return enc != nil;
}

// ---- small pipelines of its own: clearing a part of a picture, stretching one onto another, presenting

static NSString *const OWN = @"#include <metal_stdlib>\n"
"using namespace metal;\n"
"struct V { float4 p [[position]]; float2 uv; };\n"
"vertex V full(uint i [[vertex_id]], constant float4 &d [[buffer(0)]], constant float4 &r [[buffer(1)]]) {\n"
"    float2 q = float2((i << 1) & 2, i & 2);\n"
"    return { float4(q * 2 - 1, d.x, 1), r.xy + float2(q.x, 1 - q.y) * r.zw };\n"
"}\n"
"fragment float4 present(V in [[stage_in]], texture2d<float> t [[texture(0)]]) {\n"
"    constexpr sampler s(filter::linear);\n"
"    return float4(t.sample(s, float2(in.uv.x, 1 - in.uv.y)).rgb, 1);\n"
"}\n"
"fragment float4 copyColor(V in [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]]) { return t.sample(s, in.uv, level(0)); }\n"
"struct D { float d [[depth(any)]]; };\n"
"fragment D copyDepth(V in [[stage_in]], depth2d<float> t [[texture(0)]], sampler s [[sampler(0)]]) { return { t.sample(s, in.uv, level(0)) }; }\n";

static id<MTLLibrary> own() {
    static id<MTLLibrary> lib;
    if (!lib) {
        NSError *e = nil;
        lib = [dev newLibraryWithSource:OWN options:nil error:&e];
        if (!lib) LOG(@"own shaders: %@", e);
    }
    return lib;
}

static id<MTLRenderPipelineState> clearPipe(const Pass &p, bool color) {
    static std::map<std::vector<uint32_t>, id<MTLRenderPipelineState>> &all = *new std::map<std::vector<uint32_t>, id<MTLRenderPipelineState>>;
    std::vector<uint32_t> key = {p.fdepth, p.fstencil};
    for (int i = 0; i < COLORS; i++) key.push_back(p.fcolor[i]), key.push_back(color ? S.mask[i] : 0);
    id<MTLRenderPipelineState> __strong &s = all[key];
    if (s) return s;
    NSMutableString *src = [NSMutableString stringWithString:@"#include <metal_stdlib>\nusing namespace metal;\nstruct O {\n"];
    NSMutableString *set = [NSMutableString new];
    for (int i = 0; i < COLORS; i++) if (p.fcolor[i]) {
        char k = p.color[i].t->f.kind;
        NSString *type = k == 'i' ? @"int4" : k == 'u' ? @"uint4" : @"float4";
        [src appendFormat:@"%@ c%d [[color(%d)]];\n", type, i, i];
        [set appendFormat:@"o.c%d = %@(c);\n", i, type];
    }
    [src appendFormat:@"%@};\nfragment %@ clear(constant float4 &c [[buffer(0)]]) { %@ }\n", set.length ? @"" : @"float x;", set.length ? @"O" : @"void",
        set.length ? [NSString stringWithFormat:@"O o;\n%@return o;", set] : @""];
    NSError *e = nil;
    id<MTLLibrary> lib = [dev newLibraryWithSource:src options:nil error:&e];
    MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
    d.vertexFunction = [own() newFunctionWithName:@"full"];
    d.fragmentFunction = [lib newFunctionWithName:@"clear"];
    for (int i = 0; i < COLORS; i++) if (p.fcolor[i]) {
        d.colorAttachments[i].pixelFormat = (MTLPixelFormat)p.fcolor[i];
        d.colorAttachments[i].writeMask = color ? S.mask[i] & (p.opaque[i] ? 14 : 15) : 0;
    }
    d.depthAttachmentPixelFormat = (MTLPixelFormat)p.fdepth;
    d.stencilAttachmentPixelFormat = (MTLPixelFormat)p.fstencil;
    if (lib) s = [dev newRenderPipelineStateWithDescriptor:d error:&e];
    if (!s) LOG(@"clearing: %@", e);
    return s;
}

static id<MTLDepthStencilState> clearState(bool depth, bool stencil) {
    static id<MTLDepthStencilState> all[4];
    id<MTLDepthStencilState> __strong &s = all[depth | stencil << 1];
    if (s) return s;
    MTLDepthStencilDescriptor *d = [MTLDepthStencilDescriptor new];
    d.depthCompareFunction = MTLCompareFunctionAlways;
    d.depthWriteEnabled = depth;
    if (stencil) {
        MTLStencilDescriptor *t = [MTLStencilDescriptor new];
        t.depthStencilPassOperation = MTLStencilOperationReplace;
        d.frontFaceStencil = d.backFaceStencil = t;
    }
    return s = [dev newDepthStencilStateWithDescriptor:d];
}

static bool clippedScissor(int *r) {
    int x0 = 0, y0 = 0, x1 = P.w, y1 = P.h;
    if (S.scissorOn) {
        x0 = std::max(0, S.scissor[0]), y0 = std::max(0, S.scissor[1]);
        x1 = (int)std::min<int64_t>(P.w, (int64_t)S.scissor[0] + S.scissor[2]), y1 = (int)std::min<int64_t>(P.h, (int64_t)S.scissor[1] + S.scissor[3]);
    }
    r[0] = x0, r[1] = y0, r[2] = x1 - x0, r[3] = y1 - y0;
    return x1 > x0 && y1 > y0;
}

static void clear(GLbitfield bits, const float *color, float depth, int stencil) {
    static Pass p;
    targetsNow(p);
    bool anyColor = false, masked = false;
    for (int i = 0; i < COLORS; i++) if (p.color[i].t) anyColor = true, masked |= (S.mask[i] & 15) != 15;
    if (!anyColor) bits &= ~GL_COLOR_BUFFER_BIT;
    if (!p.depth.t || !S.depthMask) bits &= ~GL_DEPTH_BUFFER_BIT;
    if (!p.stencil.t) bits &= ~GL_STENCIL_BUFFER_BIT;
    if (!bits || (!anyColor && !p.depth.t)) return;
    bool whole = !S.scissorOn || (S.scissor[0] <= 0 && S.scissor[1] <= 0 && S.scissor[0] + S.scissor[2] >= p.w && S.scissor[1] + S.scissor[3] >= p.h);
    if (pend.on && !sameTargets(pend.color, pend.depth, pend.stencil, p)) flushPend();
    bool open = enc && !pend.on && sameTargets(P.color, P.depth, P.stencil, p) && P.drew;
    if (whole && !open && !((bits & GL_COLOR_BUFFER_BIT) && masked)) {
        if (!pend.on) {
            pend.on = true;
            pend.bits = 0;
            for (int i = 0; i < COLORS; i++) pend.color[i] = p.color[i];
            pend.depth = p.depth, pend.stencil = p.stencil;
        }
        pend.bits |= bits;
        if (bits & GL_COLOR_BUFFER_BIT) memcpy(pend.c, color, 16);
        if (bits & GL_DEPTH_BUFFER_BIT) pend.d = depth;
        if (bits & GL_STENCIL_BUFFER_BIT) pend.s = stencil;
        return;
    }
    if (!beginPass()) return;
    int r[4];
    if (!clippedScissor(r)) return;
    id<MTLRenderPipelineState> pipe = clearPipe(P, bits & GL_COLOR_BUFFER_BIT);
    if (!pipe) return;
    float z[4] = {depth, 0, 0, 0}, uv[4] = {0, 0, 1, 1};
    [enc setRenderPipelineState:pipe];
    [enc setViewport:(MTLViewport){0, 0, (double)P.w, (double)P.h, 0, 1}];
    [enc setScissorRect:(MTLScissorRect){(NSUInteger)r[0], (NSUInteger)r[1], (NSUInteger)r[2], (NSUInteger)r[3]}];
    [enc setCullMode:MTLCullModeNone];
    [enc setTriangleFillMode:MTLTriangleFillModeFill];
    [enc setDepthBias:0 slopeScale:0 clamp:0];
    [enc setDepthClipMode:MTLDepthClipModeClip];
    if (P.depth.t || P.stencil.t) {
        [enc setDepthStencilState:clearState(bits & GL_DEPTH_BUFFER_BIT, bits & GL_STENCIL_BUFFER_BIT)];
        [enc setStencilReferenceValue:stencil];
    }
    [enc setVertexBytes:z length:16 atIndex:0];
    [enc setVertexBytes:uv length:16 atIndex:1];
    [enc setFragmentBytes:color length:16 atIndex:0];
    [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    P.drew = true;
    memset((void *)&A, 0, sizeof A);
    A.first = true;
}

void glClear(GLbitfield bits) {
    REC(glClear(bits))
    if (pack) { if (packClear(bits)) return; }
    else if (look && (bits & GL_DEPTH_BUFFER_BIT) && !(bits & GL_COLOR_BUFFER_BIT)) lookBeforeClear();
    clear(bits, S.clearColor, S.clearDepth, S.clearStencil);
}
void glClearColor(GLfloat r, GLfloat g, GLfloat b, GLfloat a) { S.clearColor[0] = r, S.clearColor[1] = g, S.clearColor[2] = b, S.clearColor[3] = a; }
void glClearDepth(GLdouble d) { S.clearDepth = (float)std::max(0.0, std::min(1.0, d)); }
void glClearDepthf(GLfloat d) { glClearDepth(d); }
void glClearStencil(GLint s) { S.clearStencil = s; }
// One of several colors: the others keep what they have
void glClearBufferfv(GLenum what, GLint i, const GLfloat *v) {
    if (what == GL_DEPTH) return clear(GL_DEPTH_BUFFER_BIT, v, v[0], 0);
    Fbo *f = fboOf(S.drawFbo);
    GLenum keep[COLORS];
    memcpy(keep, f->draw, sizeof keep);
    for (int k = 0; k < COLORS; k++) if (k != i && f != backFbo) f->draw[k] = GL_NONE;
    clear(GL_COLOR_BUFFER_BIT, v, 1, 0);
    memcpy(f->draw, keep, sizeof keep);
}
void glClearBufferfi(GLenum, GLint, GLfloat d, GLint s) { clear(GL_DEPTH_BUFFER_BIT | GL_STENCIL_BUFFER_BIT, S.clearColor, d, s); }

// ---- copies between pictures

static bool stretch(const Attachment &from, const Attachment &to, const float *uv, const int *place, bool linear) {
    bool depth = to.t->f.kind == 'd' || to.t->f.kind == 's';
    flushPend();
    endRender();
    endBlit();
    static std::map<int, id<MTLRenderPipelineState>> &all = *new std::map<int, id<MTLRenderPipelineState>>;
    id<MTLRenderPipelineState> __strong &pipe = all[to.t->f.pf];
    if (!pipe) {
        MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
        d.vertexFunction = [own() newFunctionWithName:@"full"];
        d.fragmentFunction = [own() newFunctionWithName:depth ? @"copyDepth" : @"copyColor"];
        if (depth) d.depthAttachmentPixelFormat = to.t->f.pf;
        else d.colorAttachments[0].pixelFormat = to.t->f.pf;
        if (to.t->f.kind == 's') d.stencilAttachmentPixelFormat = to.t->f.pf;
        NSError *e = nil;
        pipe = [dev newRenderPipelineStateWithDescriptor:d error:&e];
        if (!pipe) { LOG(@"copy: %@", e); return false; }
    }
    int w = std::max(1, to.t->w >> to.level), h = std::max(1, to.t->h >> to.level);
    int x0 = std::max(0, place[0]), y0 = std::max(0, place[1]), x1 = std::min(w, place[0] + place[2]), y1 = std::min(h, place[1] + place[3]);
    if (x1 <= x0 || y1 <= y0) return true;
    MTLRenderPassDescriptor *d = [MTLRenderPassDescriptor renderPassDescriptor];
    auto put = [&](MTLRenderPassAttachmentDescriptor *a) {
        a.texture = to.t->t;
        a.level = to.level;
        a.slice = to.slice;
        a.loadAction = MTLLoadActionLoad;
        a.storeAction = MTLStoreActionStore;
    };
    if (depth) put(d.depthAttachment);
    else put(d.colorAttachments[0]);
    if (to.t->f.kind == 's') put(d.stencilAttachment);
    id<MTLRenderCommandEncoder> e = [mainCommands() renderCommandEncoderWithDescriptor:d];
    float z[4] = {0, 0, 0, 0};
    [e setRenderPipelineState:pipe];
    if (depth) [e setDepthStencilState:clearState(true, false)];
    [e setViewport:(MTLViewport){(double)place[0], (double)place[1], (double)place[2], (double)place[3], 0, 1}];
    [e setScissorRect:(MTLScissorRect){(NSUInteger)x0, (NSUInteger)y0, (NSUInteger)(x1 - x0), (NSUInteger)(y1 - y0)}];
    [e setVertexBytes:z length:16 atIndex:0];
    [e setVertexBytes:uv length:16 atIndex:1];
    id<MTLTexture> t = from.t->t;
    if (from.level || from.slice) {
        t = [t newTextureViewWithPixelFormat:t.pixelFormat textureType:MTLTextureType2D levels:NSMakeRange(from.level, 1) slices:NSMakeRange(from.slice, 1)];
        drop(t);
    }
    [e setFragmentTexture:t atIndex:0];
    Params p;
    p.min = p.mag = linear && !depth ? GL_LINEAR : GL_NEAREST;
    p.wrap[0] = p.wrap[1] = GL_CLAMP_TO_EDGE;
    [e setFragmentSamplerState:samplerOf(p, nullptr) atIndex:0];
    [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [e endEncoding];
    from.t->lastMain = to.t->lastMain = cur;
    return true;
}

static void copyPicture(const Attachment &a, const Attachment &b, int sx0, int sy0, int sx1, int sy1, int dx0, int dy0, int dx1, int dy1, bool linear) {
    if (!a.t || !b.t || !metal(a.t) || !metal(b.t)) return;
    int sw = std::max(1, a.t->w >> a.level), sh = std::max(1, a.t->h >> a.level), dw = std::max(1, b.t->w >> b.level), dh = std::max(1, b.t->h >> b.level);
    if (a.t->f.pf == b.t->f.pf && a.t != b.t && sx1 - sx0 == dx1 - dx0 && sy1 - sy0 == dy1 - dy0 && sx1 > sx0 && sy1 > sy0) {
        // Cut off what lies outside
        int cut = std::max(0, std::max(-sx0, -dx0));
        sx0 += cut, dx0 += cut;
        cut = std::max(0, std::max(-sy0, -dy0));
        sy0 += cut, dy0 += cut;
        cut = std::max(0, std::max(sx1 - sw, dx1 - dw));
        sx1 -= cut, dx1 -= cut;
        cut = std::max(0, std::max(sy1 - sh, dy1 - dh));
        sy1 -= cut, dy1 -= cut;
        if (sx1 <= sx0 || sy1 <= sy0) return;
        [mainBlit() copyFromTexture:a.t->t sourceSlice:a.slice sourceLevel:a.level sourceOrigin:MTLOriginMake(sx0, sy0, 0) sourceSize:MTLSizeMake(sx1 - sx0, sy1 - sy0, 1)
                          toTexture:b.t->t destinationSlice:b.slice destinationLevel:b.level destinationOrigin:MTLOriginMake(dx0, dy0, 0)];
        a.t->lastMain = b.t->lastMain = cur;
        return;
    }
    if (dx1 < dx0) std::swap(dx0, dx1), std::swap(sx0, sx1);
    if (dy1 < dy0) std::swap(dy0, dy1), std::swap(sy0, sy1);
    float uv[4] = {(float)sx0 / sw, (float)sy0 / sh, (float)(sx1 - sx0) / sw, (float)(sy1 - sy0) / sh};
    int place[4] = {dx0, dy0, dx1 - dx0, dy1 - dy0};
    stretch(a, b, uv, place, linear);
}

static Attachment readColor(Fbo *f) {
    int i = f->read - GL_COLOR_ATTACHMENT0;
    return i >= 0 && i < COLORS ? f->color[i] : Attachment{};
}
void glBlitFramebuffer(GLint a, GLint b, GLint c, GLint d, GLint e, GLint f, GLint g, GLint h, GLbitfield bits, GLenum filter) {
    Fbo *from = fboOf(S.readFbo), *to = fboOf(S.drawFbo);
    if (bits & GL_COLOR_BUFFER_BIT) {
        for (int i = 0; i < COLORS; i++) {
            GLenum t = to == backFbo ? (i ? GL_NONE : GL_COLOR_ATTACHMENT0) : to->draw[i];
            if (t >= GL_COLOR_ATTACHMENT0 && t < GL_COLOR_ATTACHMENT0 + COLORS) copyPicture(readColor(from), to->color[t - GL_COLOR_ATTACHMENT0], a, b, c, d, e, f, g, h, filter == GL_LINEAR);
        }
    }
    if (bits & (GL_DEPTH_BUFFER_BIT | GL_STENCIL_BUFFER_BIT)) copyPicture(from->depth, to->depth, a, b, c, d, e, f, g, h, false);
}
void glCopyTexSubImage2D(GLenum target, GLint level, GLint x, GLint y, GLint sx, GLint sy, GLsizei w, GLsizei h) {
    Fbo *f = fboOf(S.readFbo);
    Tex *t = bound(target);
    if (!t) return;
    bool depth = t->f.kind == 'd' || t->f.kind == 's';
    copyPicture(depth ? f->depth : readColor(f), {t, level, isCube(target) ? (int)(target - GL_TEXTURE_CUBE_MAP_POSITIVE_X) : 0}, sx, sy, sx + w, sy + h, x, y, x + w, y + h, false);
}
void glCopyTexImage2D(GLenum target, GLint level, GLenum internal, GLint x, GLint y, GLsizei w, GLsizei h, GLint) {
    if (Tex *t = bound(target)) define(target, t, level, internal, w, h, 1, 0, 0), glCopyTexSubImage2D(target, level, 0, 0, x, y, w, h);
}

// Pixels back to the CPU
static void readBack(const Attachment &a, int x, int y, int w, int h, GLenum format, GLenum type, void *out) {
    if (!a.t || !metal(a.t) || w < 1 || h < 1) return;
    int lw = std::max(1, a.t->w >> a.level), lh = std::max(1, a.t->h >> a.level);
    int pb = pixelBytes(format, type);
    int64_t orow = ((int64_t)(S.packRow ? S.packRow : w) * pb + S.packAlign - 1) / S.packAlign * S.packAlign;
    uint64_t skip = S.packSkipRows * orow + (uint64_t)S.packSkipPixels * pb;
    int x0 = std::max(0, x), y0 = std::max(0, y), x1 = std::min(lw, x + w), y1 = std::min(lh, y + h);
    if (x1 <= x0 || y1 <= y0) return;
    skip += (uint64_t)(y0 - y) * orow + (uint64_t)(x0 - x) * pb;
    w = x1 - x0, h = y1 - y0;
    Buf *to = S.pack ? find(bufs, S.pack) : nullptr;
    MTLBlitOption option = a.t->f.kind == 's' ? MTLBlitOptionDepthFromDepthStencil : MTLBlitOptionNone;
    const Format &f = a.t->f;
    if (to && same(format, type, f) && !f.opaque && ((uintptr_t)out + skip) % 4 == 0) {
        uint64_t off = (uintptr_t)out + skip;
        if (off + orow * (h - 1) + w * pb > to->size) return;
        [mainBlit() copyFromTexture:a.t->t sourceSlice:a.slice sourceLevel:a.level sourceOrigin:MTLOriginMake(x0, y0, 0) sourceSize:MTLSizeMake(w, h, 1) toBuffer:to->b
                  destinationOffset:off destinationBytesPerRow:orow destinationBytesPerImage:orow * h options:option];
        to->lastUse = to->lastMain = to->gpuWrite = a.t->lastMain = cur;
        return;
    }
    int64_t row = (int64_t)w * f.bytes;
    Room r = room(row * h);
    [mainBlit() copyFromTexture:a.t->t sourceSlice:a.slice sourceLevel:a.level sourceOrigin:MTLOriginMake(x0, y0, 0) sourceSize:MTLSizeMake(w, h, 1) toBuffer:r.b
              destinationOffset:r.off destinationBytesPerRow:row destinationBytesPerImage:row * h options:option];
    a.t->lastMain = cur;
    finishAll();
    uint8_t *d = (uint8_t *)out;
    if (to) moveAway(to), d = to->p + (uintptr_t)out;
    d += skip;
    if (same(format, type, f) && !f.opaque) for (int i = 0; i < h; i++) memcpy(d + orow * i, r.p + row * i, row);
    else convert(r.p, row, f.format, f.type, d, orow, format, type, w, h, f.opaque);
}
void glReadPixels(GLint x, GLint y, GLsizei w, GLsizei h, GLenum format, GLenum type, void *out) {
    Fbo *f = fboOf(S.readFbo);
    readBack(format == GL_DEPTH_COMPONENT ? f->depth : readColor(f), x, y, w, h, format, type, out);
}
void glGetTexImage(GLenum target, GLint level, GLenum format, GLenum type, void *out) {
    Tex *t = bound(target);
    if (t) readBack({t, level, isCube(target) ? (int)(target - GL_TEXTURE_CUBE_MAP_POSITIVE_X) : 0}, 0, 0, std::max(1, t->w >> level), std::max(1, t->h >> level), format, type, out);
}

#include "program.inc"
#include "draw.inc"
#include "old.inc"
#include "look.inc"
#include "pack.inc"
#include "rest.inc"
