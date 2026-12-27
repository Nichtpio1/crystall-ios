// ---------------------------------------------------------------- the rest of the state (part of gl.mm)

static bool *flag(GLenum what) {
    switch (what) {
        case GL_DEPTH_TEST: return &S.depthTest;
        case GL_CULL_FACE: return &S.cull;
        case GL_SCISSOR_TEST: return &S.scissorOn;
        case GL_STENCIL_TEST: return &S.stencilOn;
        case GL_POLYGON_OFFSET_FILL: return &S.offsetFill;
        case GL_COLOR_LOGIC_OP: return &S.logicOn;
        case GL_DEPTH_CLAMP: return &S.clamp;
        case GL_PRIMITIVE_RESTART: return &S.restart;
        default: if (compat) if (bool *b = oldFlag(what)) return b; return &S.other[what];
    }
}
void glEnable(GLenum what) { REC(glEnable(what)) if (what == GL_BLEND) S.blendOn = 255; else *flag(what) = true; }
void glDisable(GLenum what) { REC(glDisable(what)) if (what == GL_BLEND) S.blendOn = 0; else *flag(what) = false; }
void glEnablei(GLenum what, GLuint i) { if (what == GL_BLEND) S.blendOn |= 1u << i; else glEnable(what); }
void glDisablei(GLenum what, GLuint i) { if (what == GL_BLEND) S.blendOn &= ~(1u << i); else glDisable(what); }
GLboolean glIsEnabled(GLenum what) { return what == GL_BLEND ? S.blendOn & 1 : *flag(what); }
GLboolean glIsEnabledi(GLenum what, GLuint i) { return what == GL_BLEND ? S.blendOn >> i & 1 : *flag(what); }
void glBlendFuncSeparate(GLenum a, GLenum b, GLenum c, GLenum d) { REC(glBlendFuncSeparate(a, b, c, d)) S.bf[0] = a, S.bf[1] = b, S.bf[2] = c, S.bf[3] = d; }
void glBlendFunc(GLenum a, GLenum b) { glBlendFuncSeparate(a, b, a, b); }
void glBlendFuncSeparatei(GLuint, GLenum a, GLenum b, GLenum c, GLenum d) { glBlendFuncSeparate(a, b, c, d); }
void glBlendFunci(GLuint, GLenum a, GLenum b) { glBlendFunc(a, b); }
void glBlendEquationSeparate(GLenum a, GLenum b) { REC(glBlendEquationSeparate(a, b)) S.op[0] = a, S.op[1] = b; }
void glBlendEquation(GLenum a) { glBlendEquationSeparate(a, a); }
void glBlendColor(GLfloat r, GLfloat g, GLfloat b, GLfloat a) { S.blendColor[0] = r, S.blendColor[1] = g, S.blendColor[2] = b, S.blendColor[3] = a; }
// Metal's order is the other way around: alpha is the lowest bit
void glColorMaski(GLuint i, GLboolean r, GLboolean g, GLboolean b, GLboolean a) { if (i < COLORS) S.mask[i] = (r ? 8 : 0) | (g ? 4 : 0) | (b ? 2 : 0) | (a ? 1 : 0); }
void glColorMask(GLboolean r, GLboolean g, GLboolean b, GLboolean a) { REC(glColorMask(r, g, b, a)) for (int i = 0; i < COLORS; i++) glColorMaski(i, r, g, b, a); }
void glDepthFunc(GLenum f) { REC(glDepthFunc(f)) S.depthFunc = f; }
void glDepthMask(GLboolean on) { REC(glDepthMask(on)) S.depthMask = on; }
void glDepthRange(GLdouble a, GLdouble b) { S.near = (float)a, S.far = (float)b; }
void glDepthRangef(GLfloat a, GLfloat b) { S.near = a, S.far = b; }
void glCullFace(GLenum f) { REC(glCullFace(f)) S.cullFace = f; }
void glFrontFace(GLenum f) { REC(glFrontFace(f)) S.front = f; }
void glPolygonMode(GLenum, GLenum m) { S.fill = m; }
void glPolygonOffset(GLfloat slope, GLfloat units) { REC(glPolygonOffset(slope, units)) S.biasSlope = slope, S.biasUnits = units; }
void glLogicOp(GLenum o) { S.logic = o; }
void glScissor(GLint x, GLint y, GLsizei w, GLsizei h) { S.scissor[0] = x, S.scissor[1] = y, S.scissor[2] = w, S.scissor[3] = h; }
static bool viewportAsked;
void glViewport(GLint x, GLint y, GLsizei w, GLsizei h) { viewportAsked = true; S.viewport[0] = x, S.viewport[1] = y, S.viewport[2] = w, S.viewport[3] = h; }
static void sides(GLenum face, int &a, int &b) { a = face == GL_BACK, b = face != GL_FRONT; }
void glStencilFuncSeparate(GLenum face, GLenum f, GLint ref, GLuint mask) { int a, b; sides(face, a, b); for (int i = a; i <= b; i++) S.st[i].func = f, S.st[i].ref = ref, S.st[i].read = mask; }
void glStencilFunc(GLenum f, GLint ref, GLuint mask) { glStencilFuncSeparate(GL_FRONT_AND_BACK, f, ref, mask); }
void glStencilOpSeparate(GLenum face, GLenum s, GLenum d, GLenum p) { int a, b; sides(face, a, b); for (int i = a; i <= b; i++) S.st[i].sfail = s, S.st[i].dfail = d, S.st[i].pass = p; }
void glStencilOp(GLenum s, GLenum d, GLenum p) { glStencilOpSeparate(GL_FRONT_AND_BACK, s, d, p); }
void glStencilMaskSeparate(GLenum face, GLuint m) { int a, b; sides(face, a, b); for (int i = a; i <= b; i++) S.st[i].write = m; }
void glStencilMask(GLuint m) { glStencilMaskSeparate(GL_FRONT_AND_BACK, m); }
void glLineWidth(GLfloat w) { REC(glLineWidth(w)) O.lineWidth = w; }
void glPointSize(GLfloat s) { REC(glPointSize(s)) O.pointSize = s; }
void glHint(GLenum, GLenum) {}
void glPrimitiveRestartIndex(GLuint) {}  // Metal's is always the highest number, like everybody sets it
void glPointParameteri(GLenum, GLint) {}
void glProvokingVertex(GLenum) {}
void glPixelStorei(GLenum what, GLint v) {
    switch (what) {
        case GL_UNPACK_ROW_LENGTH: S.upRow = v; break;
        case GL_UNPACK_SKIP_ROWS: S.upSkipRows = v; break;
        case GL_UNPACK_SKIP_PIXELS: S.upSkipPixels = v; break;
        case GL_UNPACK_ALIGNMENT: S.upAlign = v; break;
        case GL_UNPACK_IMAGE_HEIGHT: S.upHeight = v; break;
        case GL_UNPACK_SKIP_IMAGES: S.upSkipImages = v; break;
        case GL_PACK_ROW_LENGTH: S.packRow = v; break;
        case GL_PACK_SKIP_ROWS: S.packSkipRows = v; break;
        case GL_PACK_SKIP_PIXELS: S.packSkipPixels = v; break;
        case GL_PACK_ALIGNMENT: S.packAlign = v; break;
    }
}
void glPixelStoref(GLenum what, GLfloat v) { glPixelStorei(what, (GLint)v); }
void glFlush() {}
void glFinish() { finishAll(); }
GLenum glGetError() { GLenum e = lastError; lastError = 0; return e; }

// ---- questions to the GPU

void glGenQueries(GLsizei n, GLuint *out) { for (int i = 0; i < n; i++) queries[out[i] = nextName++] = {}; }
void glDeleteQueries(GLsizei n, const GLuint *names) { for (int i = 0; i < n; i++) queries.erase(names[i]); }
GLboolean glIsQuery(GLuint n) { return queries.count(n) > 0; }
void glBeginQuery(GLenum what, GLuint n) { queries[n].serial = cur, queries[n].seen = what != GL_TIME_ELAPSED; }
void glEndQuery(GLenum) {}
void glQueryCounter(GLuint n, GLenum) { queries[n].serial = cur; }
void glGetQueryiv(GLenum, GLenum what, GLint *out) { *out = what == GL_QUERY_COUNTER_BITS ? 64 : 0; }
static uint64_t answer(GLuint n, GLenum what) {
    // There is one time for the whole picture, not for parts of it
    if (what == GL_QUERY_RESULT_AVAILABLE) return completed.load() >= queries[n].serial;
    // Alpha asks whether a chunk can be seen, and leaves it out when the answer is 0
    return queries[n].seen ? 1 : gpuNanos.load();
}
void glGetQueryObjectiv(GLuint n, GLenum what, GLint *out) { *out = (GLint)std::min<uint64_t>(answer(n, what), 0x7fffffff); }
void glGetQueryObjectuiv(GLuint n, GLenum what, GLuint *out) { *out = (GLuint)std::min<uint64_t>(answer(n, what), 0xffffffffu); }
void glGetQueryObjecti64v(GLuint n, GLenum what, GLint64 *out) { *out = (GLint64)answer(n, what); }
void glGetQueryObjectui64v(GLuint n, GLenum what, GLuint64 *out) { *out = answer(n, what); }

GLsync glFenceSync(GLenum, GLbitfield) { return (GLsync)(uintptr_t)cur; }
GLboolean glIsSync(GLsync s) { return s != nullptr; }
void glDeleteSync(GLsync) {}
void glWaitSync(GLsync, GLbitfield, GLuint64) {}  // one queue: what comes later waits anyway
static bool asked(uint64_t serial) {
    // Only looking must not cut the picture into pieces, but somebody who only looks must get an answer too
    static uint64_t last, times;
    if (completed.load() >= serial) return true;
    if (serial < cur) return false;
    times = last == serial ? times + 1 : 0;
    last = serial;
    if (times > 100) commit();
    return false;
}
GLenum glClientWaitSync(GLsync s, GLbitfield, GLuint64 nanos) {
    uint64_t serial = (uintptr_t)s;
    if (completed.load() >= serial) return GL_ALREADY_SIGNALED;
    if (!nanos) return asked(serial) ? GL_ALREADY_SIGNALED : GL_TIMEOUT_EXPIRED;
    return waitFor(serial, nanos) ? GL_CONDITION_SATISFIED : GL_TIMEOUT_EXPIRED;
}
void glGetSynciv(GLsync s, GLenum what, GLsizei max, GLsizei *length, GLint *out) {
    if (max < 1) return;
    *out = what == GL_SYNC_STATUS ? asked((uintptr_t)s) ? GL_SIGNALED : GL_UNSIGNALED : what == GL_OBJECT_TYPE ? GL_SYNC_FENCE : what == GL_SYNC_CONDITION ? GL_SYNC_GPU_COMMANDS_COMPLETE : 0;
    if (length) *length = 1;
}

// ---- everything about itself

static const char *const EXTENSIONS[] = {"GL_ARB_buffer_storage", "GL_ARB_timer_query", "GL_ARB_sampler_objects", "GL_ARB_vertex_array_object", "GL_ARB_framebuffer_object",
    "GL_ARB_map_buffer_range", "GL_ARB_copy_buffer", "GL_ARB_sync", "GL_ARB_draw_elements_base_vertex", "GL_ARB_uniform_buffer_object", "GL_ARB_texture_swizzle", "GL_ARB_depth_clamp",
    "GL_ARB_explicit_attrib_location", "GL_ARB_instanced_arrays", "GL_EXT_texture_filter_anisotropic", "GL_ARB_texture_filter_anisotropic",
    // From here on for old versions: what they or their shader mods ask for by the older name
    "GL_NV_fog_distance", "GL_ARB_shader_objects", "GL_ARB_vertex_shader", "GL_ARB_fragment_shader", "GL_ARB_shading_language_100", "GL_ARB_vertex_buffer_object", "GL_ARB_multitexture",
    "GL_ARB_draw_buffers", "GL_ARB_texture_float", "GL_ARB_depth_texture", "GL_ARB_shadow", "GL_ARB_texture_non_power_of_two", "GL_ARB_texture_rg", "GL_ARB_half_float_pixel", "GL_ARB_occlusion_query",
    "GL_ARB_texture_env_combine", "GL_ARB_texture_cube_map", "GL_ARB_shader_texture_lod", "GL_ARB_instanced_arrays", "GL_ARB_draw_instanced", "GL_EXT_framebuffer_object", "GL_EXT_framebuffer_blit",
    "GL_EXT_blend_func_separate", "GL_EXT_blend_equation_separate", "GL_EXT_secondary_color", "GL_EXT_fog_coord", "GL_EXT_packed_depth_stencil", "GL_EXT_gpu_shader4", "GL_EXT_bgra"};
#define EXTENSION_COUNT ((int)(sizeof EXTENSIONS / sizeof *EXTENSIONS) - (compat ? 0 : 29))
const GLubyte *glGetString(GLenum what) {
    static std::string name, all;
    switch (what) {
        case GL_VENDOR: return (const GLubyte *)"Crystall";
        case GL_RENDERER: if (name.empty()) name = std::string("Metal, ") + (dev ? dev.name.UTF8String : "?"); return (const GLubyte *)name.c_str();
        case GL_VERSION: return (const GLubyte *)"3.3 Crystall Metal";
        case GL_SHADING_LANGUAGE_VERSION: return (const GLubyte *)"3.30";
        case GL_EXTENSIONS: if (all.empty()) for (int i = 0; i < EXTENSION_COUNT; i++) all += std::string(EXTENSIONS[i]) + " "; return (const GLubyte *)all.c_str();
        default: return nullptr;
    }
}
const GLubyte *glGetStringi(GLenum what, GLuint i) { return what == GL_EXTENSIONS && i < EXTENSION_COUNT ? (const GLubyte *)EXTENSIONS[i] : nullptr; }

static int numbers(GLenum what, double *o) {
    if (compat) if (int n = oldNumbers(what, o)) return n;
    auto one = [&](double v) { o[0] = v; return 1; };
    auto tex = [&](GLenum t) { auto i = S.tex[S.unit].find(t); return one(i == S.tex[S.unit].end() ? 0 : i->second); };
    switch (what) {
        case GL_MAJOR_VERSION: case GL_MINOR_VERSION: return one(3);
        case GL_NUM_EXTENSIONS: return one(EXTENSION_COUNT);
        case GL_CONTEXT_PROFILE_MASK: return one(GL_CONTEXT_CORE_PROFILE_BIT);
        case GL_CONTEXT_FLAGS: return one(GL_CONTEXT_FLAG_FORWARD_COMPATIBLE_BIT);
        case GL_MAX_TEXTURE_SIZE: case GL_MAX_CUBE_MAP_TEXTURE_SIZE: case GL_MAX_RENDERBUFFER_SIZE: return one(16384);
        case GL_MAX_3D_TEXTURE_SIZE: case GL_MAX_ARRAY_TEXTURE_LAYERS: return one(2048);
        case GL_MAX_TEXTURE_BUFFER_SIZE: return one(1 << 26);
        case GL_MAX_TEXTURE_IMAGE_UNITS: case GL_MAX_VERTEX_TEXTURE_IMAGE_UNITS: return one(16);
        case GL_MAX_COMBINED_TEXTURE_IMAGE_UNITS: return one(UNITS);
        case GL_MAX_VERTEX_ATTRIBS: return one(ATTRIBUTES);
        case GL_MAX_DRAW_BUFFERS: case GL_MAX_COLOR_ATTACHMENTS: return one(COLORS);
        case GL_MAX_VERTEX_UNIFORM_COMPONENTS: case GL_MAX_FRAGMENT_UNIFORM_COMPONENTS: return one(16384);
        case GL_MAX_VERTEX_UNIFORM_VECTORS: case GL_MAX_FRAGMENT_UNIFORM_VECTORS: return one(4096);
        case GL_MAX_VARYING_COMPONENTS: return one(120);
        case GL_MAX_UNIFORM_BUFFER_BINDINGS: return one(UBOS);
        case GL_MAX_VERTEX_UNIFORM_BLOCKS: case GL_MAX_FRAGMENT_UNIFORM_BLOCKS: return one(12);
        case GL_MAX_COMBINED_UNIFORM_BLOCKS: return one(24);
        case GL_MAX_UNIFORM_BLOCK_SIZE: return one(1 << 26);
        case GL_UNIFORM_BUFFER_OFFSET_ALIGNMENT: return one(256);
        case GL_MIN_MAP_BUFFER_ALIGNMENT: return one(64);
        case GL_MAX_ELEMENTS_VERTICES: case GL_MAX_ELEMENTS_INDICES: return one(1 << 24);
        case GL_MAX_TEXTURE_MAX_ANISOTROPY: return one(16);
        case GL_MAX_TEXTURE_LOD_BIAS: return one(0);
        case GL_MAX_SAMPLES: return one(1);
        case GL_MAX_VIEWPORT_DIMS: o[0] = o[1] = 16384; return 2;
        case GL_ALIASED_LINE_WIDTH_RANGE: case GL_SMOOTH_LINE_WIDTH_RANGE: case GL_POINT_SIZE_RANGE: o[0] = o[1] = 1; return 2;
        case GL_VIEWPORT: for (int i = 0; i < 4; i++) o[i] = S.viewport[i]; return 4;
        case GL_SCISSOR_BOX: for (int i = 0; i < 4; i++) o[i] = S.scissor[i]; return 4;
        case GL_COLOR_CLEAR_VALUE: for (int i = 0; i < 4; i++) o[i] = S.clearColor[i]; return 4;
        case GL_BLEND_COLOR: for (int i = 0; i < 4; i++) o[i] = S.blendColor[i]; return 4;
        case GL_COLOR_WRITEMASK: for (int i = 0; i < 4; i++) o[i] = S.mask[0] >> (3 - i) & 1; return 4;
        case GL_POLYGON_MODE: o[0] = o[1] = S.fill; return 2;
        case GL_DEPTH_RANGE: o[0] = S.near, o[1] = S.far; return 2;
        case GL_CURRENT_PROGRAM: return one(S.prog);
        case GL_ACTIVE_TEXTURE: return one(GL_TEXTURE0 + S.unit);
        case GL_TEXTURE_BINDING_2D: return tex(GL_TEXTURE_2D);
        case GL_TEXTURE_BINDING_CUBE_MAP: return tex(GL_TEXTURE_CUBE_MAP);
        case GL_TEXTURE_BINDING_3D: return tex(GL_TEXTURE_3D);
        case GL_TEXTURE_BINDING_2D_ARRAY: return tex(GL_TEXTURE_2D_ARRAY);
        case GL_TEXTURE_BINDING_BUFFER: return tex(GL_TEXTURE_BUFFER);
        case GL_SAMPLER_BINDING: return one(S.samp[S.unit]);
        case GL_ARRAY_BUFFER_BINDING: return one(S.array);
        case GL_UNIFORM_BUFFER_BINDING: return one(S.uniform);
        case GL_COPY_READ_BUFFER_BINDING: return one(S.copyRead);
        case GL_COPY_WRITE_BUFFER_BINDING: return one(S.copyWrite);
        case GL_PIXEL_PACK_BUFFER_BINDING: return one(S.pack);
        case GL_PIXEL_UNPACK_BUFFER_BINDING: return one(S.unpack);
        case GL_ELEMENT_ARRAY_BUFFER_BINDING: { Buf *b = vaoNow() ? vaoNow()->index : looseIndex; for (auto &k : bufs) if (b && k.second == b) return one(k.first); return one(0); }
        case GL_VERTEX_ARRAY_BINDING: return one(S.vao);
        case GL_DRAW_FRAMEBUFFER_BINDING: return one(S.drawFbo);
        case GL_READ_FRAMEBUFFER_BINDING: return one(S.readFbo);
        case GL_RENDERBUFFER_BINDING: return one(S.rbo);
        case GL_DRAW_BUFFER: return one(S.drawFbo ? fboOf(S.drawFbo)->draw[0] : (GLenum)GL_BACK);
        case GL_READ_BUFFER: return one(S.readFbo ? fboOf(S.readFbo)->read : (GLenum)GL_BACK);
        case GL_BLEND_SRC_RGB: case GL_BLEND_SRC: return one(S.bf[0]);
        case GL_BLEND_DST_RGB: case GL_BLEND_DST: return one(S.bf[1]);
        case GL_BLEND_SRC_ALPHA: return one(S.bf[2]);
        case GL_BLEND_DST_ALPHA: return one(S.bf[3]);
        case GL_BLEND_EQUATION_RGB: return one(S.op[0]);
        case GL_BLEND_EQUATION_ALPHA: return one(S.op[1]);
        case GL_DEPTH_FUNC: return one(S.depthFunc);
        case GL_DEPTH_WRITEMASK: return one(S.depthMask);
        case GL_DEPTH_CLEAR_VALUE: return one(S.clearDepth);
        case GL_STENCIL_CLEAR_VALUE: return one(S.clearStencil);
        case GL_STENCIL_FUNC: return one(S.st[0].func);
        case GL_STENCIL_REF: return one(S.st[0].ref);
        case GL_STENCIL_VALUE_MASK: return one(S.st[0].read);
        case GL_STENCIL_WRITEMASK: return one(S.st[0].write);
        case GL_CULL_FACE_MODE: return one(S.cullFace);
        case GL_FRONT_FACE: return one(S.front);
        case GL_LOGIC_OP_MODE: return one(S.logic);
        case GL_LINE_WIDTH: case GL_POINT_SIZE: return one(1);
        case GL_POLYGON_OFFSET_FACTOR: return one(S.biasSlope);
        case GL_POLYGON_OFFSET_UNITS: return one(S.biasUnits);
        case GL_UNPACK_ROW_LENGTH: return one(S.upRow);
        case GL_UNPACK_SKIP_ROWS: return one(S.upSkipRows);
        case GL_UNPACK_SKIP_PIXELS: return one(S.upSkipPixels);
        case GL_UNPACK_ALIGNMENT: return one(S.upAlign);
        case GL_PACK_ROW_LENGTH: return one(S.packRow);
        case GL_PACK_ALIGNMENT: return one(S.packAlign);
        case GL_TIMESTAMP: return one((double)clock_gettime_nsec_np(CLOCK_UPTIME_RAW));
        case GL_DOUBLEBUFFER: return one(1);
        default:
            if (what == GL_BLEND || S.other.count(what) || flag(what) != &S.other[what]) return one(glIsEnabled(what));
            return one(0);
    }
}
#define GET(name, type) void name(GLenum what, type *out) { double v[16]; for (int i = 0, n = numbers(what, v); i < n; i++) out[i] = (type)v[i]; }
GET(glGetFloatv, GLfloat)
GET(glGetDoublev, GLdouble)
void glGetIntegerv(GLenum what, GLint *out) { double v[16]; for (int i = 0, n = numbers(what, v); i < n; i++) out[i] = (GLint)(int64_t)v[i]; }
void glGetInteger64v(GLenum what, GLint64 *out) { if (what == GL_TIMESTAMP) *out = clock_gettime_nsec_np(CLOCK_UPTIME_RAW); else { double v[16]; for (int i = 0, n = numbers(what, v); i < n; i++) out[i] = (GLint64)v[i]; } }
void glGetBooleanv(GLenum what, GLboolean *out) { double v[16]; for (int i = 0, n = numbers(what, v); i < n; i++) out[i] = v[i] != 0; }
void glGetIntegeri_v(GLenum what, GLuint i, GLint *out) {
    *out = 0;
    if (what == GL_UNIFORM_BUFFER_BINDING && i < UBOS) for (auto &k : bufs) if (S.ubo[i].b && k.second == S.ubo[i].b) *out = k.first;
}
void glGetVertexAttribiv(GLuint i, GLenum what, GLint *out) {
    Vao *v = vaoNow();
    if (!v || i >= ATTRIBUTES) return;
    const Attribute &a = v->a[i];
    switch (what) {
        case GL_VERTEX_ATTRIB_ARRAY_ENABLED: *out = a.on; break;
        case GL_VERTEX_ATTRIB_ARRAY_SIZE: *out = a.size; break;
        case GL_VERTEX_ATTRIB_ARRAY_STRIDE: *out = a.stride; break;
        case GL_VERTEX_ATTRIB_ARRAY_TYPE: *out = a.type; break;
        case GL_VERTEX_ATTRIB_ARRAY_NORMALIZED: *out = a.norm; break;
        case GL_VERTEX_ATTRIB_ARRAY_BUFFER_BINDING: *out = 0; for (auto &k : bufs) if (a.buf && k.second == a.buf) *out = k.first; break;
        default: *out = 0;
    }
}

// ---------------------------------------------------------------- the window

static thread_local void *framePool;
static std::atomic<bool> away{false};
static int pictures;

static void backSize() {
    CGSize s = layer.drawableSize;
    int w = std::max(1, (int)s.width), h = std::max(1, (int)s.height);
    if (backColor->w == w && backColor->h == h) return;
    define(GL_TEXTURE_2D, backColor, 0, GL_RGBA8, w, h, 1, 0, 0);
    define(GL_TEXTURE_2D, backDepth, 0, GL_DEPTH_COMPONENT24, w, h, 1, 0, 0);
    // The very first versions never say where to draw: then it is the whole window, also when that gets its size later
    if (!viewportAsked) S.viewport[2] = S.scissor[2] = w, S.viewport[3] = S.scissor[3] = h;
}

static id<MTLTexture> emptyTexture(MTLTextureType type) {
    MTLTextureDescriptor *d = [MTLTextureDescriptor new];
    d.textureType = type;
    d.pixelFormat = MTLPixelFormatRGBA8Unorm;
    d.usage = MTLTextureUsageShaderRead;
    id<MTLTexture> t = [dev newTextureWithDescriptor:d];
    uint32_t black = 0xff000000u;
    for (int i = 0; i < (type == MTLTextureTypeCube ? 6 : 1); i++) [t replaceRegion:MTLRegionMake3D(0, 0, 0, 1, 1, 1) mipmapLevel:0 slice:i withBytes:&black bytesPerRow:4 bytesPerImage:4];
    return t;
}

// The layer the game is shown on. Called once, before any gl function
API int CrystallGLAttach(void *layerPointer) {
    CAMetalLayer *l = (__bridge CAMetalLayer *)layerPointer;
    if (!dev) {
        dev = l.device ?: MTLCreateSystemDefaultDevice();
        if (!dev) return 0;
        queue = [dev newCommandQueueWithMaxCommandBufferCount:64];
        apple = [dev supportsFamily:MTLGPUFamilyApple1];
        Params p;
        p.min = p.mag = GL_NEAREST;
        plainSampler = samplerOf(p, nullptr);
        blackTexture = emptyTexture(MTLTextureType2D);
        blackCube = emptyTexture(MTLTextureTypeCube);
        blackVolume = emptyTexture(MTLTextureType3D);
        blackArray = emptyTexture(MTLTextureType2DArray);
        for (auto &c : S.constant) c[3] = 1;
        backColor = new Tex, backDepth = new Tex, backFbo = new Fbo;
        backColor->target = backDepth->target = GL_TEXTURE_2D;
        backFbo->color[0].t = backColor;
        backFbo->depth.t = backDepth;
        compat = glsl::compat = getenv("CRYSTALL_GL_OLD") != nullptr;
        if (compat) oldStart();
        look = compat && getenv("CRYSTALL_GL_LOOK");
        const char *atlas = look ? getenv("CRYSTALL_GL_ATLAS") : nullptr;
        lookAtlas = atlas ? atoi(atlas) : 0;
        pack = look && !getenv("CRYSTALL_GL_SIMPLE");
        roomStays = pack ? 2 : 0;
        LOG(@"OpenGL 3.3%s on %@", compat ? " and what was before it" : "", dev.name);
    }
    layer = l;
    layer.device = dev;
    layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    layer.framebufferOnly = YES;
    layer.opaque = YES;
    layer.maximumDrawableCount = 3;
#if TARGET_OS_OSX
    layer.displaySyncEnabled = NO;
#endif
    backSize();
    if (!S.viewport[2]) S.viewport[2] = S.scissor[2] = backColor->w, S.viewport[3] = S.scissor[3] = backColor->h;
    return 1;
}
// Which thread draws now: on 1, off 0
API void CrystallGLCurrent(int on) {
    if (on && !framePool) framePool = objc_autoreleasePoolPush();
    if (!on && framePool) {
        if (dev && (cbMain || preBlit)) commit();
        objc_autoreleasePoolPop(framePool);
        framePool = nullptr;
    }
}
// While the app is in the background nothing may be shown, the picture is only calculated
API void CrystallGLAway(int now) { away.store(now); }
// iOS hands out only as many pictures as the screen shows. Whoever asks for the next one too early waits, and the game with
// them. Without a limit (VSync off, or the switch in Crystall's settings) a picture that would have to wait is not shown.
static std::atomic<int> underway{0};  // given to the screen, not on it yet
static std::atomic<int> interval{1};
static bool showsThis() {
#if TARGET_OS_IPHONE
    static int *app = (int *)dlsym(RTLD_DEFAULT, "CrystallFreeFPS");
    if (interval.load() && !(app && *app)) return true;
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

API void CrystallGLInterval(int n) { interval.store(n); }

API void CrystallGLSwap(void) {
    if (!dev || !layer) return;
    if (pack) packPictureDone();
    else if (look) lookPictureDone();
    flushPend();
    // Three pictures on their way are enough, more only make it slow to react
    if (cur > 3) waitFor(cur - 3);
    id<CAMetalDrawable> drawable = nil;
    id<MTLTexture> from = metal(backColor);
    if (!away.load() && from && showsThis()) drawable = [layer nextDrawable];
    if (drawable) {
        willShow(drawable);
        endRender();
        endBlit();
        static id<MTLRenderPipelineState> pipe;
        if (!pipe) {
            MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
            d.vertexFunction = [own() newFunctionWithName:@"full"];
            d.fragmentFunction = [own() newFunctionWithName:@"present"];
            d.colorAttachments[0].pixelFormat = drawable.texture.pixelFormat;
            NSError *e = nil;
            pipe = [dev newRenderPipelineStateWithDescriptor:d error:&e];
            if (!pipe) LOG(@"presenting: %@", e);
        }
        MTLRenderPassDescriptor *d = [MTLRenderPassDescriptor renderPassDescriptor];
        d.colorAttachments[0].texture = drawable.texture;
        d.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        d.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> e = [mainCommands() renderCommandEncoderWithDescriptor:d];
        float z[4] = {0, 0, 0, 0}, uv[4] = {0, 0, 1, 1};
        if (pipe) {
            [e setRenderPipelineState:pipe];
            [e setVertexBytes:z length:16 atIndex:0];
            [e setVertexBytes:uv length:16 atIndex:1];
            [e setFragmentTexture:from atIndex:0];
            [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        }
        [e endEncoding];
        backColor->lastMain = cur;
    }
    commit(drawable);
    drawable = nil;
    pictures++;
    if (framePool) {
        objc_autoreleasePoolPop(framePool);
        framePool = objc_autoreleasePoolPush();
    }
    backSize();
}

API int CrystallGLPictures(void) { return pictures; }

// The picture as a file, for the tests
API int CrystallGLSave(const char *path) {
    if (!dev || !backColor->t) return 0;
    int w = backColor->w, h = backColor->h;
    std::vector<uint8_t> v((size_t)w * h * 4), turned(v.size());
    GLuint pack = S.pack;
    int row = S.packRow, rows = S.packSkipRows, pixels = S.packSkipPixels, align = S.packAlign;
    S.pack = 0, S.packRow = S.packSkipRows = S.packSkipPixels = 0, S.packAlign = 4;
    readBack({backColor, 0, 0}, 0, 0, w, h, GL_RGBA, GL_UNSIGNED_BYTE, v.data());
    S.pack = pack, S.packRow = row, S.packSkipRows = rows, S.packSkipPixels = pixels, S.packAlign = align;
    for (int y = 0; y < h; y++) memcpy(&turned[(size_t)y * w * 4], &v[(size_t)(h - 1 - y) * w * 4], w * 4);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(turned.data(), w, h, 8, w * 4, space, (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
    CGImageRef image = CGBitmapContextCreateImage(c);
    CGImageDestinationRef to = CGImageDestinationCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:@(path)], CFSTR("public.png"), 1, nullptr);
    CGImageDestinationAddImage(to, image, nullptr);
    bool ok = CGImageDestinationFinalize(to);
    CFRelease(to);
    CGImageRelease(image);
    CGContextRelease(c);
    CGColorSpaceRelease(space);
    return ok;
}
