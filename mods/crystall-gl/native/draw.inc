// ---------------------------------------------------------------- vertices and drawing (part of gl.mm)

void glGenVertexArrays(GLsizei n, GLuint *out) { for (int i = 0; i < n; i++) vaos[out[i] = nextName++] = new Vao; }
void glDeleteVertexArrays(GLsizei n, const GLuint *names) {
    for (int i = 0; i < n; i++) if (Vao *v = names[i] ? find(vaos, names[i]) : nullptr) {
        if (S.vao == names[i]) S.vao = 0;
        vaos.erase(names[i]);
        delete v;
    }
}
GLboolean glIsVertexArray(GLuint n) { return n && find(vaos, n); }
void glBindVertexArray(GLuint n) { S.vao = n; }
void glEnableVertexAttribArray(GLuint i) { Vao *v = vaoNow(); if (v && i < ATTRIBUTES && !v->a[i].on) v->a[i].on = true, v->dirty = true; }
void glDisableVertexAttribArray(GLuint i) { Vao *v = vaoNow(); if (v && i < ATTRIBUTES && v->a[i].on) v->a[i].on = false, v->dirty = true; }
static bool setPointer(Attribute &a, GLint size, GLenum type, bool norm, bool integer, GLsizei stride, const void *at) {
    static const int bytes[] = {1, 1, 2, 2, 4, 4, 4, 0, 0, 0, 8, 2};
    int one = type >= GL_BYTE && type <= GL_HALF_FLOAT ? bytes[type - GL_BYTE] : 4;
    if (size == GL_BGRA) size = 4;
    if (!stride) stride = type == GL_INT_2_10_10_10_REV || type == GL_UNSIGNED_INT_2_10_10_10_REV ? 4 : one * size;
    Buf *b = S.array ? find(bufs, S.array) : nullptr;
    if (a.size == size && a.type == type && a.norm == norm && a.integer == integer && a.stride == stride && a.off == (uint64_t)at && a.buf == b) return false;
    a.size = size, a.type = type, a.norm = norm, a.integer = integer, a.stride = stride, a.off = (uint64_t)at, a.buf = b;
    return true;
}
static void pointer(GLuint i, GLint size, GLenum type, bool norm, bool integer, GLsizei stride, const void *at) {
    Vao *v = vaoNow();
    if (!v || i >= ATTRIBUTES) return fail(GL_INVALID_OPERATION);
    if (setPointer(v->a[i], size, type, norm, integer, stride, at)) v->dirty = true;
}
void glVertexAttribPointer(GLuint i, GLint size, GLenum type, GLboolean norm, GLsizei stride, const void *at) { pointer(i, size, type, norm, false, stride, at); }
void glVertexAttribIPointer(GLuint i, GLint size, GLenum type, GLsizei stride, const void *at) { pointer(i, size, type, false, true, stride, at); }
void glVertexAttribDivisor(GLuint i, GLuint d) { Vao *v = vaoNow(); if (v && i < ATTRIBUTES) v->a[i].divisor = d, v->dirty = true; }
static void constant(GLuint i, float a, float b, float c, float d) { if (i < ATTRIBUTES) S.constant[i][0] = a, S.constant[i][1] = b, S.constant[i][2] = c, S.constant[i][3] = d; }
void glVertexAttrib1f(GLuint i, GLfloat a) { constant(i, a, 0, 0, 1); }
void glVertexAttrib2f(GLuint i, GLfloat a, GLfloat b) { constant(i, a, b, 0, 1); }
void glVertexAttrib3f(GLuint i, GLfloat a, GLfloat b, GLfloat c) { constant(i, a, b, c, 1); }
void glVertexAttrib4f(GLuint i, GLfloat a, GLfloat b, GLfloat c, GLfloat d) { constant(i, a, b, c, d); }
void glVertexAttrib4fv(GLuint i, const GLfloat *v) { constant(i, v[0], v[1], v[2], v[3]); }
void glVertexAttrib4Nub(GLuint i, GLubyte a, GLubyte b, GLubyte c, GLubyte d) { constant(i, a / 255.f, b / 255.f, c / 255.f, d / 255.f); }

// How an attribute is stored, as Metal says it. Asked for whole numbers or not
static MTLVertexFormat vertexFormat(GLenum type, int size, bool norm, glsl::Base base) {
    int k = size - 1;
    switch (type) {
        case GL_FLOAT: return (MTLVertexFormat)(MTLVertexFormatFloat + k);
        case GL_HALF_FLOAT: return size == 1 ? MTLVertexFormatHalf : (MTLVertexFormat)(MTLVertexFormatHalf2 + k - 1);
        case GL_UNSIGNED_INT: case GL_INT: return (MTLVertexFormat)((base == glsl::UINT ? MTLVertexFormatUInt : MTLVertexFormatInt) + k);
        case GL_INT_2_10_10_10_REV: return MTLVertexFormatInt1010102Normalized;
        case GL_UNSIGNED_INT_2_10_10_10_REV: return MTLVertexFormatUInt1010102Normalized;
        case GL_UNSIGNED_BYTE:
            if (norm) return size == 1 ? MTLVertexFormatUCharNormalized : (MTLVertexFormat)(MTLVertexFormatUChar2Normalized + k - 1);
            return size == 1 ? MTLVertexFormatUChar : (MTLVertexFormat)(MTLVertexFormatUChar2 + k - 1);
        case GL_BYTE:
            if (norm) return size == 1 ? MTLVertexFormatCharNormalized : (MTLVertexFormat)(MTLVertexFormatChar2Normalized + k - 1);
            return size == 1 ? MTLVertexFormatChar : (MTLVertexFormat)(MTLVertexFormatChar2 + k - 1);
        case GL_UNSIGNED_SHORT:
            if (norm) return size == 1 ? MTLVertexFormatUShortNormalized : (MTLVertexFormat)(MTLVertexFormatUShort2Normalized + k - 1);
            return size == 1 ? MTLVertexFormatUShort : (MTLVertexFormat)(MTLVertexFormatUShort2 + k - 1);
        case GL_SHORT:
            if (norm) return size == 1 ? MTLVertexFormatShortNormalized : (MTLVertexFormat)(MTLVertexFormatShort2Normalized + k - 1);
            return size == 1 ? MTLVertexFormatShort : (MTLVertexFormat)(MTLVertexFormatShort2 + k - 1);
        default: return MTLVertexFormatFloat4;
    }
}
static bool whole(GLenum type, bool norm) { return !norm && type != GL_FLOAT && type != GL_HALF_FLOAT && type != GL_INT_2_10_10_10_REV && type != GL_UNSIGNED_INT_2_10_10_10_REV; }
static bool isSigned(GLenum type) { return type == GL_BYTE || type == GL_SHORT || type == GL_INT; }

// type byte of the key: bits 0-3 which type, 4-5 size, 6 normalized, 7 on
static uint8_t packType(const Attribute &a) {
    int t = a.type == GL_INT_2_10_10_10_REV ? 12 : a.type == GL_UNSIGNED_INT_2_10_10_10_REV ? 13 : (int)(a.type - GL_BYTE);
    return (uint8_t)(128 | (a.norm ? 64 : 0) | (a.size - 1) << 4 | (t & 15));
}
static GLenum unpackType(uint8_t k) { int t = k & 15; return t == 12 ? GL_INT_2_10_10_10_REV : t == 13 ? GL_UNSIGNED_INT_2_10_10_10_REV : GL_BYTE + t; }

static void sortOut(Vao *v) {
    v->dirty = false;
    memset(&v->key, 0, sizeof v->key);
    Layout &l = v->layout;
    l.n = 0;
    uint32_t left = 0;
    for (int i = 0; i < ATTRIBUTES; i++) if (v->a[i].on && v->a[i].buf) left |= 1u << i;
    while (left) {
        // Everything of one buffer that fits into one stride belongs together
        int first = __builtin_ctz(left);
        const Attribute &f = v->a[first];
        uint64_t low = f.off;
        for (int i = first; i < ATTRIBUTES; i++) {
            const Attribute &a = v->a[i];
            if ((left >> i & 1) && a.buf == f.buf && a.stride == f.stride && a.divisor == f.divisor && a.off < low && f.off - a.off < (uint64_t)f.stride) low = a.off;
        }
        low &= ~3ull;
        int slot = l.n++;
        l.bufs[slot] = {f.buf, low};
        v->key.stride[slot] = f.stride;
        v->key.divisor[slot] = f.divisor;
        for (int i = first; i < ATTRIBUTES; i++) {
            const Attribute &a = v->a[i];
            if (!(left >> i & 1) || a.buf != f.buf || a.stride != f.stride || a.divisor != f.divisor || a.off < low || a.off - low >= (uint64_t)f.stride) continue;
            v->key.slot[i] = slot;
            v->key.type[i] = packType(a);
            v->key.off[i] = (uint16_t)(a.off - low);
            left &= ~(1u << i);
        }
        if (left >> first & 1) left &= ~(1u << first), l.n--;
    }
}

static MTLBlendFactor factor(GLenum f) {
    switch (f) {
        case GL_ZERO: return MTLBlendFactorZero;
        case GL_ONE: return MTLBlendFactorOne;
        case GL_SRC_COLOR: return MTLBlendFactorSourceColor;
        case GL_ONE_MINUS_SRC_COLOR: return MTLBlendFactorOneMinusSourceColor;
        case GL_SRC_ALPHA: return MTLBlendFactorSourceAlpha;
        case GL_ONE_MINUS_SRC_ALPHA: return MTLBlendFactorOneMinusSourceAlpha;
        case GL_DST_COLOR: return MTLBlendFactorDestinationColor;
        case GL_ONE_MINUS_DST_COLOR: return MTLBlendFactorOneMinusDestinationColor;
        case GL_DST_ALPHA: return MTLBlendFactorDestinationAlpha;
        case GL_ONE_MINUS_DST_ALPHA: return MTLBlendFactorOneMinusDestinationAlpha;
        case GL_SRC_ALPHA_SATURATE: return MTLBlendFactorSourceAlphaSaturated;
        case GL_CONSTANT_COLOR: return MTLBlendFactorBlendColor;
        case GL_ONE_MINUS_CONSTANT_COLOR: return MTLBlendFactorOneMinusBlendColor;
        case GL_CONSTANT_ALPHA: return MTLBlendFactorBlendAlpha;
        case GL_ONE_MINUS_CONSTANT_ALPHA: return MTLBlendFactorOneMinusBlendAlpha;
        default: return MTLBlendFactorOne;
    }
}
static MTLBlendOperation operation(GLenum o) {
    switch (o) {
        case GL_FUNC_SUBTRACT: return MTLBlendOperationSubtract;
        case GL_FUNC_REVERSE_SUBTRACT: return MTLBlendOperationReverseSubtract;
        case GL_MIN: return MTLBlendOperationMin;
        case GL_MAX: return MTLBlendOperationMax;
        default: return MTLBlendOperationAdd;
    }
}
static MTLCompareFunction compare(GLenum f) { return (MTLCompareFunction)(f - GL_NEVER); }

// Decimals in memory for a whole number in the shader: OpenGL leaves open what comes out, Metal refuses. It gets the constant
static bool usable(const glsl::Input &in, uint8_t type) { return type && (in.base == glsl::FLOAT || whole(unpackType(type), type & 64)); }

static id<MTLRenderPipelineState> build(Prog *p, const PipeKey &k) {
    if (p->broken) return nil;
    // Whole numbers in memory that the shader wants as decimals, or with the other sign (Metal takes neither): the shader is made again
    bool again = false;
    for (auto &in : p->g.inputs) {
        uint8_t t = in.location < ATTRIBUTES ? k.v.type[in.location] : 0;
        if (!t || !whole(unpackType(t), t & 64) || p->opt.casts.count(in.name)) continue;
        glsl::Base memory = isSigned(unpackType(t)) ? glsl::INT : glsl::UINT;
        if (in.base != memory) {
            p->opt.casts[in.name] = memory;
            again = true;
        }
    }
    if (again) {
        glsl::Program g;
        std::string log;
        if (glsl::build(p->vs, p->fs, p->opt, g, log)) {
            p->g.msl[0] = g.msl[0];
            p->g.msl[1] = g.msl[1];
            p->g.inputs = g.inputs;
            forget(p);
        } else LOG(@"%s", log.c_str());
    }
    if (!p->vf) p->vf = function(p->g.msl[0], "vertex");
    id<MTLFunction> __strong &ff = p->g.alphaTest ? p->ffTest[k.alpha] : k.logic ? p->ffLogic : p->ff;
    if (!ff) ff = p->g.alphaTest ? tested(p, k.alpha) : function(k.logic ? glsl::orReverse(p->g.msl[1]) : p->g.msl[1], "fragment");
    if (!p->vf || !ff) { p->broken = true; return nil; }
    MTLVertexDescriptor *vd = [MTLVertexDescriptor vertexDescriptor];
    bool constants = false;
    for (auto &in : p->g.inputs) for (int c = 0; c < in.columns; c++) {
        int at = in.location + c;
        if (at >= ATTRIBUTES) continue;
        MTLVertexAttributeDescriptor *a = vd.attributes[at];
        uint8_t t = usable(in, k.v.type[at]) ? k.v.type[at] : 0;
        if (t) {
            a.format = vertexFormat(unpackType(t), (t >> 4 & 3) + 1, t & 64, in.base);
            a.offset = k.v.off[at];
            a.bufferIndex = VERTEX_SLOT - k.v.slot[at];
            MTLVertexBufferLayoutDescriptor *l = vd.layouts[VERTEX_SLOT - k.v.slot[at]];
            l.stride = k.v.stride[k.v.slot[at]];
            if (int d = k.v.divisor[k.v.slot[at]]) l.stepFunction = MTLVertexStepFunctionPerInstance, l.stepRate = d;
        } else {
            a.format = in.base == glsl::FLOAT ? MTLVertexFormatFloat4 : in.base == glsl::UINT ? MTLVertexFormatUInt4 : MTLVertexFormatInt4;
            a.offset = at * 16;
            a.bufferIndex = CONSTANT_SLOT;
            constants = true;
        }
    }
    if (constants) {
        vd.layouts[CONSTANT_SLOT].stride = ATTRIBUTES * 16;
        vd.layouts[CONSTANT_SLOT].stepFunction = MTLVertexStepFunctionConstant;
        vd.layouts[CONSTANT_SLOT].stepRate = 0;
    }
    MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
    d.vertexFunction = p->vf;
    d.vertexDescriptor = vd;
    bool color = false;
    for (int i = 0; i < COLORS; i++) if (k.color[i]) {
        MTLRenderPipelineColorAttachmentDescriptor *c = d.colorAttachments[i];
        c.pixelFormat = (MTLPixelFormat)k.color[i];
        c.writeMask = p->g.outputs >> i & 1 ? k.mask[i] : 0;
        color |= c.writeMask != 0;
        if (!k.blend[i] || k.logic) continue;
        c.blendingEnabled = YES;
        c.sourceRGBBlendFactor = (MTLBlendFactor)k.bf[0];
        c.destinationRGBBlendFactor = (MTLBlendFactor)k.bf[1];
        c.sourceAlphaBlendFactor = (MTLBlendFactor)k.bf[2];
        c.destinationAlphaBlendFactor = (MTLBlendFactor)k.bf[3];
        c.rgbBlendOperation = (MTLBlendOperation)k.op[0];
        c.alphaBlendOperation = (MTLBlendOperation)k.op[1];
    }
    // Without anything to write and without discard the graphics chip can leave the fragment shader out
    bool needed = color || p->g.fragDepth || (p->g.alphaTest ? p->g.discards || k.alpha : p->g.msl[1].find("discard") != std::string::npos);
    d.fragmentFunction = needed ? ff : nil;
    d.depthAttachmentPixelFormat = (MTLPixelFormat)k.depth;
    d.stencilAttachmentPixelFormat = (MTLPixelFormat)k.stencil;
    d.inputPrimitiveTopology = k.shape == 0 ? MTLPrimitiveTopologyClassPoint : k.shape == 1 ? MTLPrimitiveTopologyClassLine : MTLPrimitiveTopologyClassTriangle;
    NSError *e = nil;
    id<MTLRenderPipelineState> s = [dev newRenderPipelineStateWithDescriptor:d error:&e];
    if (!s) LOG(@"a pipeline: %@", e.localizedDescription);
    return s;
}

static id<MTLDepthStencilState> depthState() {
    bool stencil = S.stencilOn && P.stencil.t, depth = S.depthTest && P.depth.t;
    // The same animal once more, but by another shader: never quite the same place
    GLenum func = packPhase && !packSame && S.depthFunc == GL_EQUAL ? GL_LEQUAL : S.depthFunc;
    uint64_t key = (depth ? func - GL_NEVER : 7) | (uint64_t)(depth && S.depthMask) << 3 | (uint64_t)stencil << 4;
    if (stencil) for (int i = 0; i < 2; i++) for (uint64_t v : {(uint64_t)S.st[i].func, (uint64_t)S.st[i].sfail, (uint64_t)S.st[i].dfail, (uint64_t)S.st[i].pass, (uint64_t)S.st[i].read & 255, (uint64_t)S.st[i].write & 255}) key = key * 1099511628211ull + v;
    static std::unordered_map<uint64_t, id<MTLDepthStencilState>> &all = *new std::unordered_map<uint64_t, id<MTLDepthStencilState>>;
    static uint64_t lastKey = ~0ull;
    static id<MTLDepthStencilState> last;
    if (key == lastKey) return last;
    lastKey = key;
    id<MTLDepthStencilState> __strong &s = all[key];
    if (!s) {
        MTLDepthStencilDescriptor *d = [MTLDepthStencilDescriptor new];
        d.depthCompareFunction = depth ? compare(func) : MTLCompareFunctionAlways;
        d.depthWriteEnabled = depth && S.depthMask;
        if (stencil) {
            auto op = [](GLenum o) {
                switch (o) {
                    case GL_ZERO: return MTLStencilOperationZero;
                    case GL_REPLACE: return MTLStencilOperationReplace;
                    case GL_INCR: return MTLStencilOperationIncrementClamp;
                    case GL_DECR: return MTLStencilOperationDecrementClamp;
                    case GL_INVERT: return MTLStencilOperationInvert;
                    case GL_INCR_WRAP: return MTLStencilOperationIncrementWrap;
                    case GL_DECR_WRAP: return MTLStencilOperationDecrementWrap;
                    default: return MTLStencilOperationKeep;
                }
            };
            for (int i = 0; i < 2; i++) {
                MTLStencilDescriptor *t = [MTLStencilDescriptor new];
                t.stencilCompareFunction = compare(S.st[i].func);
                t.stencilFailureOperation = op(S.st[i].sfail);
                t.depthFailureOperation = op(S.st[i].dfail);
                t.depthStencilPassOperation = op(S.st[i].pass);
                t.readMask = S.st[i].read;
                t.writeMask = S.st[i].write;
                if (i) d.backFaceStencil = t;
                else d.frontFaceStencil = t;
            }
        }
        s = [dev newDepthStencilStateWithDescriptor:d];
    }
    return last = s;
}

static void vbuf(id<MTLBuffer> b, uint64_t off, int at) {
    if (A.vb[at] == (__bridge void *)b) {
        if (A.vo[at] != off) [enc setVertexBufferOffset:off atIndex:at], A.vo[at] = off;
        return;
    }
    [enc setVertexBuffer:b offset:off atIndex:at];
    A.vb[at] = (__bridge void *)b;
    A.vo[at] = off;
}
static void fbuf(id<MTLBuffer> b, uint64_t off, int at) {
    if (A.fb[at] == (__bridge void *)b) {
        if (A.fo[at] != off) [enc setFragmentBufferOffset:off atIndex:at], A.fo[at] = off;
        return;
    }
    [enc setFragmentBuffer:b offset:off atIndex:at];
    A.fb[at] = (__bridge void *)b;
    A.fo[at] = off;
}

static void textures(Prog *p) {
    for (size_t i = 0; i < p->g.samplers.size(); i++) {
        const glsl::Sampler &s = p->g.samplers[i];
        static const GLenum targets[] = {GL_TEXTURE_2D, GL_TEXTURE_CUBE_MAP, GL_TEXTURE_3D, GL_TEXTURE_2D_ARRAY, GL_TEXTURE_BUFFER};
        for (int e = 0; e < s.count; e++) {
            int unit = p->units[i][e];
            GLuint name = 0;
            for (auto &b : S.tex[unit]) if (b.first == targets[s.kind]) name = b.second;
            Tex *t = name ? find(texs, name) : nullptr;
            id<MTLTexture> m = nil;
            id<MTLSamplerState> samp = plainSampler;
            if (t && s.kind == glsl::Sampler::BUFFER) {
                m = texels(t);
                if (t->buffer) t->buffer->lastUse = t->buffer->lastMain = cur;
            } else if (t) {
                m = t->view ?: seen(t);
                if (m) {
                    t->lastMain = cur;
                    if (S.samp[unit]) {
                        Samp *q = find(samps, S.samp[unit]);
                        samp = q ? samplerOf(q->p, t) : plainSampler;
                    } else {
                        if (!t->sampler) t->sampler = samplerOf(t->p, t);
                        samp = t->sampler;
                    }
                }
            }
            if (!m) m = s.kind == glsl::Sampler::CUBE ? blackCube : s.kind == glsl::Sampler::VOLUME ? blackVolume : s.kind == glsl::Sampler::ARRAY ? blackArray : s.kind == glsl::Sampler::FLAT ? blackTexture : nil;
            if (!m) continue;
            void *mp = (__bridge void *)m, *sp = (__bridge void *)samp;
            if (s.slot[0] >= 0) {
                int at = s.slot[0] + e;
                if (A.vt[at] != mp) [enc setVertexTexture:m atIndex:at], A.vt[at] = mp;
                if (at < 16 && A.vs[at] != sp && s.kind != glsl::Sampler::BUFFER) [enc setVertexSamplerState:samp atIndex:at], A.vs[at] = sp;
            }
            if (s.slot[1] >= 0) {
                int at = s.slot[1] + e;
                if (A.ft[at] != mp) [enc setFragmentTexture:m atIndex:at], A.ft[at] = mp;
                if (at < 16 && A.fs[at] != sp && s.kind != glsl::Sampler::BUFFER) [enc setFragmentSamplerState:samp atIndex:at], A.fs[at] = sp;
            }
        }
    }
}

// Textures are made and filled before the pass goes on: making one may need a copy, which ends the pass
static void readyTextures(Prog *p) {
    static const GLenum targets[] = {GL_TEXTURE_2D, GL_TEXTURE_CUBE_MAP, GL_TEXTURE_3D, GL_TEXTURE_2D_ARRAY};
    for (size_t i = 0; i < p->g.samplers.size(); i++) {
        if (p->g.samplers[i].kind == glsl::Sampler::BUFFER) continue;
        for (int unit : p->units[i]) for (auto &b : S.tex[unit]) if (b.first == targets[p->g.samplers[i].kind] && b.second) {
            Tex *t = find(texs, b.second);
            if (t && (!t->t || (int)t->t.mipmapLevelCount < std::min(t->levels, fullLevels(t)))) metal(t), t->sampler = nil;
        }
    }
}

static bool prepare(int shape) {
    Prog *p = drawProg ?: find(progs, S.prog);
    Vao *v = drawVao ?: vaoNow();
    if (!p || !p->linked || !v) return false;
    if (packSkip) return false;
    if (look && !pack) lookBeforeDraw();
    readyTextures(p);
    if (!beginPass()) return false;
    int r[4];
    if (!clippedScissor(r)) return false;
    if (S.cull && S.cullFace == GL_FRONT_AND_BACK && shape == 2) return false;
    if (v->dirty) sortOut(v);

    static PipeKey k;
    memset(&k, 0, sizeof k);
    k.v = v->key;
    for (int i = 0; i < COLORS; i++) if (P.fcolor[i]) {
        k.color[i] = P.fcolor[i];
        k.mask[i] = S.mask[i] & (P.opaque[i] ? 14 : 15);
        k.blend[i] = S.blendOn >> i & 1;
    }
    k.depth = P.fdepth, k.stencil = P.fstencil;
    if (S.blendOn) for (int i = 0; i < 4; i++) k.bf[i] = factor(S.bf[i]);
    if (S.blendOn) for (int i = 0; i < 2; i++) k.op[i] = operation(S.op[i]);
    k.logic = S.logicOn && S.logic == GL_OR_REVERSE && apple;
    k.shape = shape;
    if (p->g.alphaTest && O.alphaOn && O.alphaFunc != GL_ALWAYS && !p->pack) k.alpha = (uint8_t)(O.alphaFunc - GL_NEVER + 1);
    id<MTLRenderPipelineState> pipe = nil;
    if (p->last < p->pipes.size() && !memcmp(&p->pipes[p->last].first, &k, sizeof k)) pipe = p->pipes[p->last].second;
    else {
        size_t i = 0;
        while (i < p->pipes.size() && memcmp(&p->pipes[i].first, &k, sizeof k)) i++;
        if (i == p->pipes.size()) p->pipes.push_back({k, build(p, k)});
        p->last = i;
        pipe = p->pipes[i].second;
    }
    if (!pipe) return false;
    if (A.pipe != (__bridge void *)pipe) [enc setRenderPipelineState:pipe], A.pipe = (__bridge void *)pipe;

    if (A.first || memcmp(A.viewport, S.viewport, 16) || A.near != S.near || A.far != S.far) {
        [enc setViewport:(MTLViewport){(double)S.viewport[0], (double)S.viewport[1], (double)S.viewport[2], (double)S.viewport[3], S.near, S.far}];
        memcpy(A.viewport, S.viewport, 16);
        A.near = S.near, A.far = S.far;
    }
    if (A.first || memcmp(A.scissor, r, 16)) {
        [enc setScissorRect:(MTLScissorRect){(NSUInteger)r[0], (NSUInteger)r[1], (NSUInteger)r[2], (NSUInteger)r[3]}];
        memcpy(A.scissor, r, 16);
    }
    int cull = !S.cull ? 0 : S.cullFace == GL_FRONT ? 1 : 2, front = S.front == GL_CCW, fill = S.fill == GL_LINE, clamp = S.clamp;
    if (A.first || A.cull != cull) [enc setCullMode:(MTLCullMode)cull], A.cull = cull;
    if (A.first || A.front != front) [enc setFrontFacingWinding:front ? MTLWindingClockwise : MTLWindingCounterClockwise], A.front = front;  // y is flipped, so the winding is too
    if (A.first || A.fill != fill) [enc setTriangleFillMode:fill ? MTLTriangleFillModeLines : MTLTriangleFillModeFill], A.fill = fill;
    if (A.first || A.clamp != clamp) [enc setDepthClipMode:clamp ? MTLDepthClipModeClamp : MTLDepthClipModeClip], A.clamp = clamp;
    float bias[2] = {S.offsetFill ? S.biasUnits : 0, S.offsetFill ? S.biasSlope : 0};
    if (A.first || memcmp(A.bias, bias, 8)) [enc setDepthBias:bias[0] slopeScale:bias[1] clamp:0], memcpy(A.bias, bias, 8);
    if (memcmp(A.blend, S.blendColor, 16)) [enc setBlendColorRed:S.blendColor[0] green:S.blendColor[1] blue:S.blendColor[2] alpha:S.blendColor[3]], memcpy(A.blend, S.blendColor, 16);
    if (P.depth.t || P.stencil.t) {
        id<MTLDepthStencilState> d = depthState();
        if (A.depth != (__bridge void *)d) [enc setDepthStencilState:d], A.depth = (__bridge void *)d;
        if (S.stencilOn && (A.sref[0] != S.st[0].ref || A.sref[1] != S.st[1].ref)) {
            [enc setStencilFrontReferenceValue:S.st[0].ref backReferenceValue:S.st[1].ref];
            A.sref[0] = S.st[0].ref, A.sref[1] = S.st[1].ref;
        }
    }

    // Uniforms
    for (int s = 0; s < 2; s++) {
        int at = p->g.globalsSlot[s];
        if (at < 0 || (A.prog == p && A.version[s] == p->version[s])) continue;
        A.version[s] = p->version[s];
        size_t n = p->data[s].size();
        if (n > 4096) {
            Room m = room(n);
            memcpy(m.p, p->data[s].data(), n);
            if (s) fbuf(m.b, m.off, at);
            else vbuf(m.b, m.off, at);
        } else if (s) [enc setFragmentBytes:p->data[s].data() length:n atIndex:at], A.fb[at] = nullptr;
        else [enc setVertexBytes:p->data[s].data() length:n atIndex:at], A.vb[at] = nullptr;
    }
    A.prog = p;
    for (size_t i = 0; i < p->g.blocks.size(); i++) {
        auto &u = S.ubo[p->binding[i]];
        if (!u.b || !u.b->b) continue;
        id<MTLBuffer> b = u.b->b;
        uint64_t off = u.off;
        if (off + p->g.blocks[i].size > u.b->cap) {
            // Shorter than the shader says: Metal reads all of it
            Room m = room(p->g.blocks[i].size);
            memset(m.p, 0, p->g.blocks[i].size);
            if (off < u.b->size) memcpy(m.p, u.b->p + off, std::min<uint64_t>(p->g.blocks[i].size, u.b->size - off));
            b = m.b, off = m.off;
        } else u.b->lastUse = u.b->lastMain = cur;
        if (p->g.blocks[i].slot[0] >= 0) vbuf(b, off, p->g.blocks[i].slot[0]);
        if (p->g.blocks[i].slot[1] >= 0) fbuf(b, off, p->g.blocks[i].slot[1]);
    }
    textures(p);
    for (auto &in : p->g.inputs) if (in.location < ATTRIBUTES && !usable(in, v->key.type[in.location])) {
        [enc setVertexBytes:drawConstant ?: S.constant length:sizeof S.constant atIndex:CONSTANT_SLOT];
        break;
    }
    P.drew = true;
    A.first = false;
    return true;
}

// first: how many vertices to skip, for every buffer that goes on with the vertices
static bool vertices(int64_t first) {
    Vao *v = drawVao ?: vaoNow();
    for (int i = 0; i < v->layout.n; i++) {
        Buf *b = v->layout.bufs[i].buf;
        if (!b || !b->b) return false;
        uint64_t off = v->layout.bufs[i].off + (v->key.divisor[i] ? 0 : first * v->key.stride[i]);
        if (off >= b->cap) return false;
        vbuf(b->b, off, VERTEX_SLOT - i);
        b->lastUse = b->lastMain = cur;
    }
    return true;
}

static int shapeOf(GLenum mode) { return mode == GL_POINTS ? 0 : mode == GL_LINES || mode == GL_LINE_STRIP || mode == GL_LINE_LOOP ? 1 : 2; }
static MTLPrimitiveType primitive(GLenum mode) {
    switch (mode) {
        case GL_POINTS: return MTLPrimitiveTypePoint;
        case GL_LINES: return MTLPrimitiveTypeLine;
        case GL_LINE_STRIP: case GL_LINE_LOOP: return MTLPrimitiveTypeLineStrip;
        case GL_TRIANGLE_STRIP: case QUAD_STRIP: return MTLPrimitiveTypeTriangleStrip;
        default: return MTLPrimitiveTypeTriangle;
    }
}

// The squares of Minecraft before 1.17, all with the same list
static id<MTLBuffer> squares(int n) {
    static id<MTLBuffer> list;
    static int have;
    if (n <= have) return list;
    have = std::max(n, std::max(8192, have * 2));
    drop(list);
    list = [dev newBufferWithLength:(NSUInteger)have * 24 options:MTLResourceStorageModeShared];
    uint32_t *o = (uint32_t *)list.contents;
    for (uint32_t i = 0; i < (uint32_t)have * 4; i += 4) for (uint32_t k : {0, 1, 2, 2, 3, 0}) *o++ = i + k;
    return list;
}

// Metal has no fans, no squares and no closed lines: the vertices are listed instead
static bool unknownToMetal(GLenum mode) { return mode == GL_TRIANGLE_FAN || mode == POLYGON || mode == GL_LINE_LOOP || mode == QUADS; }
template <class F> static Room listed(GLenum mode, int count, int &n, F at) {
    if (mode == POLYGON) mode = GL_TRIANGLE_FAN;
    n = mode == GL_TRIANGLE_FAN ? std::max(0, count - 2) * 3 : mode == GL_LINE_LOOP ? count + 1 : count / 4 * 6;
    Room r = room(std::max(4, n * 4));
    uint32_t *o = (uint32_t *)r.p;
    if (mode == GL_TRIANGLE_FAN) for (int i = 0; i + 2 < count; i++) *o++ = at(0), *o++ = at(i + 1), *o++ = at(i + 2);
    else if (mode == GL_LINE_LOOP) for (int i = 0; i <= count; i++) *o++ = at(i % count);
    else for (int i = 0; i + 3 < count; i += 4) for (int k : {0, 1, 2, 2, 3, 0}) *o++ = at(i + k);
    return r;
}

static void arrays(GLenum mode, GLint first, GLsizei count, GLsizei instances) {
    if (count < 1 || instances < 1 || !prepare(shapeOf(mode))) return;
    if (mode == QUADS) {
        if (count >= 4 && vertices(first)) [enc drawIndexedPrimitives:MTLPrimitiveTypeTriangle indexCount:count / 4 * 6 indexType:MTLIndexTypeUInt32 indexBuffer:squares(count / 4) indexBufferOffset:0 instanceCount:instances];
        return;
    }
    if (unknownToMetal(mode)) {
        int n;
        Room r = listed(mode, count, n, [](int i) { return (uint32_t)i; });
        if (n && vertices(first)) [enc drawIndexedPrimitives:primitive(mode) indexCount:n indexType:MTLIndexTypeUInt32 indexBuffer:r.b indexBufferOffset:r.off instanceCount:instances];
        return;
    }
    if (vertices(0)) [enc drawPrimitives:primitive(mode) vertexStart:first vertexCount:count instanceCount:instances];
}

static uint32_t indexAt(const uint8_t *p, GLenum type, int i) {
    return type == GL_UNSIGNED_BYTE ? p[i] : type == GL_UNSIGNED_SHORT ? ((const uint16_t *)p)[i] : ((const uint32_t *)p)[i];
}

static void elements(GLenum mode, GLsizei count, GLenum type, uint64_t off, GLsizei instances, GLint base) {
    Buf *b = vaoNow() ? vaoNow()->index : nullptr;
    if (count < 1 || instances < 1 || !b || !b->b) return;
    int size = type == GL_UNSIGNED_BYTE ? 1 : type == GL_UNSIGNED_SHORT ? 2 : 4;
    if (off + (uint64_t)count * size > b->cap) return;
    bool list = unknownToMetal(mode) || size == 1 || off % size;
    if (list && b->gpuWrite > completed.load()) waitFor(b->gpuWrite);
    if (!prepare(shapeOf(mode))) return;
    id<MTLBuffer> from = b->b;
    if (list) {
        const uint8_t *p = b->p + off;
        Room r;
        if (unknownToMetal(mode)) r = listed(mode, count, count, [&](int i) { return indexAt(p, type, i); });
        else {
            r = room(count * 4);
            for (int i = 0; i < count; i++) ((uint32_t *)r.p)[i] = indexAt(p, type, i);
        }
        if (!count) return;
        from = r.b, off = r.off, size = 4;
    } else b->lastUse = b->lastMain = cur;
    // The first vertex goes into the buffer's place, not into the draw: some Macs mix the pieces up otherwise
    bool number = base && !drawProg && find(progs, S.prog)->g.vertexId;
    if (!vertices(number ? 0 : base)) return;
    MTLIndexType t = size == 2 ? MTLIndexTypeUInt16 : MTLIndexTypeUInt32;
    if (number) [enc drawIndexedPrimitives:primitive(mode) indexCount:count indexType:t indexBuffer:from indexBufferOffset:off instanceCount:instances baseVertex:base baseInstance:0];
    else [enc drawIndexedPrimitives:primitive(mode) indexCount:count indexType:t indexBuffer:from indexBufferOffset:off instanceCount:instances];
}

void glDrawArrays(GLenum mode, GLint first, GLsizei count) { if (!oldArrays(mode, first, count)) arrays(mode, first, count, 1); }
void glDrawArraysInstanced(GLenum mode, GLint first, GLsizei count, GLsizei n) { arrays(mode, first, count, n); }
void glMultiDrawArrays(GLenum mode, const GLint *first, const GLsizei *count, GLsizei n) { for (int i = 0; i < n; i++) glDrawArrays(mode, first[i], count[i]); }
void glDrawElements(GLenum mode, GLsizei count, GLenum type, const void *at) { if (!oldElements(mode, count, type, (uint64_t)at, 0)) elements(mode, count, type, (uint64_t)at, 1, 0); }
void glDrawRangeElements(GLenum mode, GLuint, GLuint, GLsizei count, GLenum type, const void *at) { glDrawElements(mode, count, type, at); }
void glDrawElementsBaseVertex(GLenum mode, GLsizei count, GLenum type, const void *at, GLint base) { if (!oldElements(mode, count, type, (uint64_t)at, base)) elements(mode, count, type, (uint64_t)at, 1, base); }
void glDrawRangeElementsBaseVertex(GLenum mode, GLuint, GLuint, GLsizei count, GLenum type, const void *at, GLint base) { glDrawElementsBaseVertex(mode, count, type, at, base); }
void glDrawElementsInstanced(GLenum mode, GLsizei count, GLenum type, const void *at, GLsizei n) { elements(mode, count, type, (uint64_t)at, n, 0); }
void glDrawElementsInstancedBaseVertex(GLenum mode, GLsizei count, GLenum type, const void *at, GLsizei n, GLint base) { elements(mode, count, type, (uint64_t)at, n, base); }
void glMultiDrawElements(GLenum mode, const GLsizei *count, GLenum type, const void *const *at, GLsizei n) { for (int i = 0; i < n; i++) glDrawElements(mode, count[i], type, at[i]); }
// How Sodium draws the world: one preparation, then only the places change
void glMultiDrawElementsBaseVertex(GLenum mode, const GLsizei *count, GLenum type, const void *const *at, GLsizei n, const GLint *base) {
    Buf *b = vaoNow() ? vaoNow()->index : nullptr;
    int size = type == GL_UNSIGNED_SHORT ? 2 : 4;
    bool plain = b && b->b && type != GL_UNSIGNED_BYTE && !unknownToMetal(mode) && find(progs, S.prog) && !find(progs, S.prog)->g.vertexId;
    if (!plain || compat) { for (int i = 0; i < n; i++) glDrawElementsBaseVertex(mode, count[i], type, at[i], base[i]); return; }
    if (n < 1 || !prepare(shapeOf(mode))) return;
    b->lastUse = b->lastMain = cur;
    MTLPrimitiveType prim = primitive(mode);
    MTLIndexType t = size == 2 ? MTLIndexTypeUInt16 : MTLIndexTypeUInt32;
    for (int i = 0; i < n; i++) {
        if (count[i] < 1 || (uint64_t)at[i] + (uint64_t)count[i] * size > b->cap || !vertices(base[i])) continue;
        [enc drawIndexedPrimitives:prim indexCount:count[i] indexType:t indexBuffer:b->b indexBufferOffset:(uint64_t)at[i] instanceCount:1];
    }
}
