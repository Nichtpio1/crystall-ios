// ---------------------------------------------------------------- shaders and programs (part of gl.mm)

GLuint glCreateShader(GLenum type) { Shader *s = new Shader; s->type = type; shaders[nextName] = s; return nextName++; }
static void letGo(Shader *s) { if (s && !--s->refs) delete s; }
void glDeleteShader(GLuint n) {
    Shader *s = n ? find(shaders, n) : nullptr;
    if (s) shaders.erase(n), letGo(s);
}
GLboolean glIsShader(GLuint n) { return n && find(shaders, n); }
void glShaderSource(GLuint n, GLsizei count, const GLchar *const *text, const GLint *length) {
    Shader *s = find(shaders, n);
    if (!s) return fail(GL_INVALID_VALUE);
    s->src.clear();
    for (int i = 0; i < count; i++) s->src.append(text[i], length && length[i] >= 0 ? (size_t)length[i] : strlen(text[i]));
    s->src = s->src.c_str();  // a zero at the end is not part of it
}
// The work is done when the program is linked: both shaders are needed for it
void glCompileShader(GLuint n) {
    Shader *s = find(shaders, n);
    if (!s) return;
    s->compiled = true;
    s->ok = s->type == GL_VERTEX_SHADER || s->type == GL_FRAGMENT_SHADER;
    s->log = s->ok ? "" : "Metal has only vertex and fragment shaders";
}
static void text(const std::string &s, GLsizei max, GLsizei *length, GLchar *out) {
    int n = max > 0 && out ? std::min((int)s.size(), max - 1) : 0;
    if (out && max > 0) memcpy(out, s.data(), n), out[n] = 0;
    if (length) *length = n;
}
void glGetShaderiv(GLuint n, GLenum what, GLint *out) {
    Shader *s = find(shaders, n);
    if (!s) return;
    switch (what) {
        case GL_COMPILE_STATUS: *out = s->ok; break;
        case GL_INFO_LOG_LENGTH: *out = s->log.empty() ? 0 : (GLint)s->log.size() + 1; break;
        case GL_SHADER_SOURCE_LENGTH: *out = (GLint)s->src.size() + 1; break;
        case GL_SHADER_TYPE: *out = s->type; break;
        default: *out = 0;
    }
}
void glGetShaderInfoLog(GLuint n, GLsizei max, GLsizei *length, GLchar *out) { Shader *s = find(shaders, n); text(s ? s->log : "", max, length, out); }
void glGetShaderSource(GLuint n, GLsizei max, GLsizei *length, GLchar *out) { Shader *s = find(shaders, n); text(s ? s->src : "", max, length, out); }

GLuint glCreateProgram() { progs[nextName] = new Prog; return nextName++; }
static void bury(GLuint n, Prog *p) {
    for (auto &k : p->pipes) drop(k.second);
    for (Shader *s : p->shaders) letGo(s);
    progs.erase(n);
    if (A.prog == p) A.prog = nullptr;
    delete p;
}
void glDeleteProgram(GLuint n) {
    Prog *p = n ? find(progs, n) : nullptr;
    if (!p) return;
    if (S.prog == n) p->dead = true;
    else bury(n, p);
}
GLboolean glIsProgram(GLuint n) { return n && find(progs, n); }
void glAttachShader(GLuint n, GLuint shader) {
    Prog *p = find(progs, n);
    Shader *s = find(shaders, shader);
    if (p && s) p->shaders.push_back(s), s->refs++;
}
void glDetachShader(GLuint n, GLuint shader) {
    Prog *p = find(progs, n);
    Shader *s = find(shaders, shader);
    if (!p || !s) return;
    for (size_t i = 0; i < p->shaders.size(); i++) if (p->shaders[i] == s) { p->shaders.erase(p->shaders.begin() + i); letGo(s); return; }
}
void glBindAttribLocation(GLuint n, GLuint at, const GLchar *name) { if (Prog *p = find(progs, n)) p->opt.inputs[name] = at; }
void glBindFragDataLocation(GLuint n, GLuint at, const GLchar *name) { if (Prog *p = find(progs, n)) p->opt.outputs[name] = at; }
void glBindFragDataLocationIndexed(GLuint n, GLuint at, GLuint, const GLchar *name) { glBindFragDataLocation(n, at, name); }

static void put(Prog *p, int place, glsl::Base from, int rows, int cols, int count, const void *data, bool turn) {
    if (!p || place < 0 || place >= (int)p->places.size()) return;
    Prog::Place at = p->places[place];
    const uint32_t *in = (const uint32_t *)data;
    if (at.sampler >= 0) {
        for (int i = 0; i < count && at.element + i < (int)p->units[at.sampler].size(); i++) p->units[at.sampler][at.element + i] = std::min<uint32_t>(in[i], UNITS - 1);
        return;
    }
    const glsl::Uniform &u = p->g.uniforms[at.uniform];
    int r = std::min(rows, u.rows), c = std::min(cols, u.cols);
    for (int s = 0; s < 2; s++) {
        if (u.off[s] < 0) continue;
        bool changed = false;
        for (int e = 0; e < count && at.element + e < u.count; e++) {
            uint8_t *base = p->data[s].data() + u.off[s] + (at.element + e) * u.stride[s];
            const uint32_t *v = in + e * rows * cols;
            for (int k = 0; k < c; k++) {
                uint32_t col[4];
                for (int i = 0; i < r; i++) {
                    uint32_t x = turn ? v[i * cols + k] : v[k * rows + i];
                    if (u.base == glsl::BOOL) x = x && x != 0x80000000u;
                    else if (u.base == glsl::FLOAT && from != glsl::FLOAT) { float f = from == glsl::INT ? (float)(int32_t)x : (float)x; memcpy(&x, &f, 4); }
                    col[i] = x;
                }
                if (memcmp(base + k * u.column[s], col, r * 4)) memcpy(base + k * u.column[s], col, r * 4), changed = true;
            }
        }
        if (changed) p->version[s]++;
    }
}

static id<MTLLibrary> library(const std::string &msl, const char *what) {
    MTLCompileOptions *o = [MTLCompileOptions new];
    o.languageVersion = MTLLanguageVersion2_3;
    o.preserveInvariance = YES;
    NSError *e = nil;
    id<MTLLibrary> lib = [dev newLibraryWithSource:@(msl.c_str()) options:o error:&e];
    if (!lib) LOG(@"%s shader: %@\n%s", what, e.localizedDescription, msl.c_str());
    return lib;
}
static id<MTLFunction> function(const std::string &msl, const char *what) { return [library(msl, what) newFunctionWithName:@"main0"]; }
// With function constant 0: which alpha test
static id<MTLFunction> tested(Prog *p, int alpha) {
    if (!p->testLibrary) p->testLibrary = library(p->g.msl[1], "fragment");
    MTLFunctionConstantValues *v = [MTLFunctionConstantValues new];
    int32_t n = alpha;
    [v setConstantValue:&n type:MTLDataTypeInt atIndex:0];
    NSError *e = nil;
    id<MTLFunction> f = [p->testLibrary newFunctionWithName:@"main0" constantValues:v error:&e];
    if (!f) LOG(@"fragment shader: %@", e.localizedDescription);
    return f;
}
static void forget(Prog *p) {
    p->vf = p->ff = p->ffLogic = nil, p->testLibrary = nil;
    for (auto &f : p->ffTest) f = nil;
}

static bool link(Prog *p);
void glLinkProgram(GLuint n) {
    Prog *p = find(progs, n);
    if (!p) return fail(GL_INVALID_VALUE);
    p->vs.clear(), p->fs.clear(), p->log.clear();
    p->linked = p->broken = false;
    bool other = false;
    for (Shader *s : p->shaders) {
        if (s->type == GL_VERTEX_SHADER) p->vs = s->src;
        else if (s->type == GL_FRAGMENT_SHADER) p->fs = s->src;
        else other = true;
    }
    if (other || p->vs.empty() || p->fs.empty()) {
        p->log = other ? "Metal has only vertex and fragment shaders" : "a vertex and a fragment shader are needed";
        return;
    }
    p->opt.casts.clear();
    link(p);
}
static bool link(Prog *p) {
    p->cast.clear();
    p->g = {};
    if (!glsl::build(p->vs, p->fs, p->opt, p->g, p->log)) {
        LOG(@"a program does not link: %s", p->log.c_str());
        return false;
    }
    for (auto &k : p->pipes) drop(k.second);
    p->pipes.clear();
    forget(p);
    p->builtin.clear(), p->looked = false, p->given = 0;
    p->places.clear(), p->firstPlace.clear(), p->samplerPlace.clear(), p->units.clear();
    for (int s = 0; s < 2; s++) p->data[s].assign(p->g.globals[s], 0), p->version[s]++;
    for (size_t i = 0; i < p->g.uniforms.size(); i++) {
        p->firstPlace.push_back((int)p->places.size());
        for (int e = 0; e < p->g.uniforms[i].count; e++) p->places.push_back({(int)i, e, -1});
    }
    for (size_t i = 0; i < p->g.samplers.size(); i++) {
        p->samplerPlace.push_back((int)p->places.size());
        p->units.push_back(std::vector<int>(p->g.samplers[i].count, 0));
        for (int e = 0; e < p->g.samplers[i].count; e++) p->places.push_back({-1, e, (int)i});
    }
    p->binding.assign(p->g.blocks.size(), 0);
    for (size_t i = 0; i < p->g.uniforms.size(); i++) {
        const glsl::Uniform &u = p->g.uniforms[i];
        std::vector<float> v = u.start;
        if (v.empty()) continue;
        // vec3(1.0): the same number everywhere
        while ((int)v.size() < u.rows * u.cols) v.push_back(v.size() == 1 || u.start.size() == 1 ? v[0] : 0);
        if (u.base == glsl::FLOAT || u.base == glsl::BOOL) put(p, p->firstPlace[i], glsl::FLOAT, u.rows, u.cols, 1, v.data(), false);
        else {
            int32_t w[16];
            for (int k = 0; k < u.rows * u.cols && k < 16; k++) w[k] = (int32_t)v[k];
            put(p, p->firstPlace[i], glsl::INT, u.rows, u.cols, 1, w, false);
        }
    }
    return p->linked = true;
}
void glValidateProgram(GLuint) {}
void glGetProgramiv(GLuint n, GLenum what, GLint *out) {
    Prog *p = find(progs, n);
    if (!p) return;
    size_t longest = 0;
    switch (what) {
        case GL_LINK_STATUS: case GL_VALIDATE_STATUS: *out = p->linked; break;
        case GL_DELETE_STATUS: *out = p->dead; break;
        case GL_INFO_LOG_LENGTH: *out = p->log.empty() ? 0 : (GLint)p->log.size() + 1; break;
        case GL_ATTACHED_SHADERS: *out = (GLint)p->shaders.size(); break;
        case GL_ACTIVE_UNIFORMS: *out = (GLint)(p->g.uniforms.size() + p->g.samplers.size()); break;
        case GL_ACTIVE_UNIFORM_MAX_LENGTH:
            for (auto &u : p->g.uniforms) longest = std::max(longest, u.name.size() + 4);
            for (auto &u : p->g.samplers) longest = std::max(longest, u.name.size() + 4);
            *out = (GLint)longest;
            break;
        case GL_ACTIVE_ATTRIBUTES: *out = (GLint)p->g.inputs.size(); break;
        case GL_ACTIVE_ATTRIBUTE_MAX_LENGTH: for (auto &u : p->g.inputs) longest = std::max(longest, u.name.size() + 1); *out = (GLint)longest; break;
        case GL_ACTIVE_UNIFORM_BLOCKS: *out = (GLint)p->g.blocks.size(); break;
        case GL_ACTIVE_UNIFORM_BLOCK_MAX_NAME_LENGTH: for (auto &u : p->g.blocks) longest = std::max(longest, u.name.size() + 1); *out = (GLint)longest; break;
        default: *out = 0;
    }
}
void glGetProgramInfoLog(GLuint n, GLsizei max, GLsizei *length, GLchar *out) { Prog *p = find(progs, n); text(p ? p->log : "", max, length, out); }
void glUseProgram(GLuint n) {
    REC(glUseProgram(n))
    GLuint before = S.prog;
    S.prog = n;
    if (before == n || !before) return;
    Prog *p = find(progs, before);
    if (p && p->dead) bury(before, p);
}

GLint glGetUniformLocation(GLuint n, const GLchar *name) {
    Prog *p = find(progs, n);
    if (!p || !name) return -1;
    std::string s = name;
    int element = 0;
    size_t open = s.rfind('[');
    if (open != std::string::npos && s.back() == ']') element = atoi(s.c_str() + open + 1);
    else open = std::string::npos;
    for (int round = 0; round < 2; round++) {
        std::string plain = round ? s.substr(0, open) : s;
        int e = round ? element : 0;
        for (size_t i = 0; i < p->g.uniforms.size(); i++) if (p->g.uniforms[i].name == plain) return e < p->g.uniforms[i].count ? p->firstPlace[i] + e : -1;
        for (size_t i = 0; i < p->g.samplers.size(); i++) if (p->g.samplers[i].name == plain) return e < p->g.samplers[i].count ? p->samplerPlace[i] + e : -1;
        if (open == std::string::npos) break;
    }
    return -1;
}
GLint glGetAttribLocation(GLuint n, const GLchar *name) {
    Prog *p = find(progs, n);
    if (p) for (auto &i : p->g.inputs) if (i.name == name) return i.location;
    return -1;
}
GLint glGetFragDataLocation(GLuint n, const GLchar *name) { Prog *p = find(progs, n); if (!p) return -1; auto i = p->opt.outputs.find(name); return i == p->opt.outputs.end() ? 0 : i->second; }
static GLenum typeOf(const glsl::Uniform &u) {
    if (u.cols > 1) {
        static const GLenum m[3][3] = {{GL_FLOAT_MAT2, GL_FLOAT_MAT2x3, GL_FLOAT_MAT2x4}, {GL_FLOAT_MAT3x2, GL_FLOAT_MAT3, GL_FLOAT_MAT3x4}, {GL_FLOAT_MAT4x2, GL_FLOAT_MAT4x3, GL_FLOAT_MAT4}};
        return m[u.cols - 2][u.rows - 2];
    }
    static const GLenum v[4][4] = {{GL_FLOAT, GL_FLOAT_VEC2, GL_FLOAT_VEC3, GL_FLOAT_VEC4}, {GL_INT, GL_INT_VEC2, GL_INT_VEC3, GL_INT_VEC4},
                                   {GL_UNSIGNED_INT, GL_UNSIGNED_INT_VEC2, GL_UNSIGNED_INT_VEC3, GL_UNSIGNED_INT_VEC4}, {GL_BOOL, GL_BOOL_VEC2, GL_BOOL_VEC3, GL_BOOL_VEC4}};
    return v[u.base][u.rows - 1];
}
static GLenum typeOf(const glsl::Sampler &s) {
    bool i = s.base == glsl::INT, u = s.base == glsl::UINT;
    switch (s.kind) {
        case glsl::Sampler::CUBE: return s.shadow ? GL_SAMPLER_CUBE_SHADOW : GL_SAMPLER_CUBE;
        case glsl::Sampler::VOLUME: return i ? GL_INT_SAMPLER_3D : u ? GL_UNSIGNED_INT_SAMPLER_3D : GL_SAMPLER_3D;
        case glsl::Sampler::ARRAY: return s.shadow ? GL_SAMPLER_2D_ARRAY_SHADOW : GL_SAMPLER_2D_ARRAY;
        case glsl::Sampler::BUFFER: return i ? GL_INT_SAMPLER_BUFFER : u ? GL_UNSIGNED_INT_SAMPLER_BUFFER : GL_SAMPLER_BUFFER;
        default: return s.shadow ? GL_SAMPLER_2D_SHADOW : i ? GL_INT_SAMPLER_2D : u ? GL_UNSIGNED_INT_SAMPLER_2D : GL_SAMPLER_2D;
    }
}
void glGetActiveUniform(GLuint n, GLuint i, GLsizei max, GLsizei *length, GLint *size, GLenum *type, GLchar *name) {
    Prog *p = find(progs, n);
    if (!p) return;
    size_t u = p->g.uniforms.size();
    if (i >= u + p->g.samplers.size()) return fail(GL_INVALID_VALUE);
    bool loose = i < u;
    if (size) *size = loose ? p->g.uniforms[i].count : p->g.samplers[i - u].count;
    if (type) *type = loose ? typeOf(p->g.uniforms[i]) : typeOf(p->g.samplers[i - u]);
    text(loose ? p->g.uniforms[i].name + (p->g.uniforms[i].array ? "[0]" : "") : p->g.samplers[i - u].name + (p->g.samplers[i - u].count > 1 ? "[0]" : ""), max, length, name);
}
void glGetActiveAttrib(GLuint n, GLuint i, GLsizei max, GLsizei *length, GLint *size, GLenum *type, GLchar *name) {
    Prog *p = find(progs, n);
    if (!p || i >= p->g.inputs.size()) return;
    glsl::Uniform u;
    u.base = p->g.inputs[i].base;
    u.rows = p->g.inputs[i].size;
    if (size) *size = 1;
    if (type) *type = typeOf(u);
    text(p->g.inputs[i].name, max, length, name);
}
GLuint glGetUniformBlockIndex(GLuint n, const GLchar *name) {
    Prog *p = find(progs, n);
    if (p) for (size_t i = 0; i < p->g.blocks.size(); i++) if (p->g.blocks[i].name == name) return (GLuint)i;
    return GL_INVALID_INDEX;
}
void glUniformBlockBinding(GLuint n, GLuint i, GLuint at) { Prog *p = find(progs, n); if (p && i < p->binding.size() && at < UBOS) p->binding[i] = at; }
void glGetActiveUniformBlockName(GLuint n, GLuint i, GLsizei max, GLsizei *length, GLchar *out) { Prog *p = find(progs, n); if (p && i < p->g.blocks.size()) text(p->g.blocks[i].name, max, length, out); }
void glGetActiveUniformBlockiv(GLuint n, GLuint i, GLenum what, GLint *out) {
    Prog *p = find(progs, n);
    if (!p || i >= p->g.blocks.size()) return;
    *out = what == GL_UNIFORM_BLOCK_DATA_SIZE ? p->g.blocks[i].size : what == GL_UNIFORM_BLOCK_BINDING ? p->binding[i] : what == GL_UNIFORM_BLOCK_NAME_LENGTH ? (int)p->g.blocks[i].name.size() + 1 : 0;
}

#define NOW find(progs, S.prog)
#define VECTOR(n, args, ...) \
    void glUniform##n##f(GLint l, args(GLfloat)) { GLfloat v[] = {__VA_ARGS__}; put(NOW, l, glsl::FLOAT, n, 1, 1, v, false); } \
    void glUniform##n##i(GLint l, args(GLint)) { GLint v[] = {__VA_ARGS__}; put(NOW, l, glsl::INT, n, 1, 1, v, false); } \
    void glUniform##n##ui(GLint l, args(GLuint)) { GLuint v[] = {__VA_ARGS__}; put(NOW, l, glsl::UINT, n, 1, 1, v, false); } \
    void glUniform##n##fv(GLint l, GLsizei c, const GLfloat *v) { put(NOW, l, glsl::FLOAT, n, 1, c, v, false); } \
    void glUniform##n##iv(GLint l, GLsizei c, const GLint *v) { put(NOW, l, glsl::INT, n, 1, c, v, false); } \
    void glUniform##n##uiv(GLint l, GLsizei c, const GLuint *v) { put(NOW, l, glsl::UINT, n, 1, c, v, false); }
#define ONE(t) t a
#define TWO(t) t a, t b
#define THREE(t) t a, t b, t c
#define FOUR(t) t a, t b, t c, t d
VECTOR(1, ONE, a)
VECTOR(2, TWO, a, b)
VECTOR(3, THREE, a, b, c)
VECTOR(4, FOUR, a, b, c, d)
#define MATRIX(name, cols, rows) void glUniformMatrix##name##fv(GLint l, GLsizei c, GLboolean turn, const GLfloat *v) { put(NOW, l, glsl::FLOAT, rows, cols, c, v, turn); }
MATRIX(2, 2, 2) MATRIX(3, 3, 3) MATRIX(4, 4, 4) MATRIX(2x3, 2, 3) MATRIX(3x2, 3, 2) MATRIX(2x4, 2, 4) MATRIX(4x2, 4, 2) MATRIX(3x4, 3, 4) MATRIX(4x3, 4, 3)
static void getUniform(GLuint n, GLint l, void *out) {
    Prog *p = find(progs, n);
    if (!p || l < 0 || l >= (int)p->places.size()) return;
    Prog::Place at = p->places[l];
    if (at.sampler >= 0) { *(GLint *)out = p->units[at.sampler][at.element]; return; }
    const glsl::Uniform &u = p->g.uniforms[at.uniform];
    int s = u.off[0] >= 0 ? 0 : 1;
    for (int c = 0; c < u.cols; c++) memcpy((float *)out + c * u.rows, p->data[s].data() + u.off[s] + at.element * u.stride[s] + c * u.column[s], u.rows * 4);
}
void glGetUniformfv(GLuint n, GLint l, GLfloat *out) { getUniform(n, l, out); }
void glGetUniformiv(GLuint n, GLint l, GLint *out) { getUniform(n, l, out); }
void glGetUniformuiv(GLuint n, GLint l, GLuint *out) { getUniform(n, l, out); }
