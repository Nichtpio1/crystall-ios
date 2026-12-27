// ---------------------------------------------------------------- what OpenGL could before 3.2 (part of gl.mm), see old.h

// ---- matrices

static Mat mul(const Mat &a, const Mat &b) {
    Mat r;
    for (int c = 0; c < 4; c++) for (int i = 0; i < 4; i++) {
        r.m[c * 4 + i] = a.m[i] * b.m[c * 4] + a.m[4 + i] * b.m[c * 4 + 1] + a.m[8 + i] * b.m[c * 4 + 2] + a.m[12 + i] * b.m[c * 4 + 3];
    }
    return r;
}
static Mat turned(const Mat &a) { Mat r; for (int c = 0; c < 4; c++) for (int i = 0; i < 4; i++) r.m[c * 4 + i] = a.m[i * 4 + c]; return r; }
static Mat inverse(const Mat &a) {
    const float *m = a.m;
    float s[6] = {m[0] * m[5] - m[4] * m[1], m[0] * m[6] - m[4] * m[2], m[0] * m[7] - m[4] * m[3], m[1] * m[6] - m[5] * m[2], m[1] * m[7] - m[5] * m[3], m[2] * m[7] - m[6] * m[3]};
    float c[6] = {m[8] * m[13] - m[12] * m[9], m[8] * m[14] - m[12] * m[10], m[8] * m[15] - m[12] * m[11], m[9] * m[14] - m[13] * m[10], m[9] * m[15] - m[13] * m[11], m[10] * m[15] - m[14] * m[11]};
    float det = s[0] * c[5] - s[1] * c[4] + s[2] * c[3] + s[3] * c[2] - s[4] * c[1] + s[5] * c[0];
    Mat r;
    if (det == 0) return r;
    float d = 1 / det;
    float o[16] = {m[5] * c[5] - m[6] * c[4] + m[7] * c[3], -m[1] * c[5] + m[2] * c[4] - m[3] * c[3], m[13] * s[5] - m[14] * s[4] + m[15] * s[3], -m[9] * s[5] + m[10] * s[4] - m[11] * s[3],
                   -m[4] * c[5] + m[6] * c[2] - m[7] * c[1], m[0] * c[5] - m[2] * c[2] + m[3] * c[1], -m[12] * s[5] + m[14] * s[2] - m[15] * s[1], m[8] * s[5] - m[10] * s[2] + m[11] * s[1],
                   m[4] * c[4] - m[5] * c[2] + m[7] * c[0], -m[0] * c[4] + m[1] * c[2] - m[3] * c[0], m[12] * s[4] - m[13] * s[2] + m[15] * s[0], -m[8] * s[4] + m[9] * s[2] - m[11] * s[0],
                   -m[4] * c[3] + m[5] * c[1] - m[6] * c[0], m[0] * c[3] - m[1] * c[1] + m[2] * c[0], -m[12] * s[3] + m[13] * s[1] - m[14] * s[0], m[8] * s[3] - m[9] * s[1] + m[10] * s[0]};
    for (int i = 0; i < 16; i++) r.m[i] = o[i] * d;
    return r;
}
static void times(const Mat &a, const float *v, float *o) { for (int i = 0; i < 4; i++) o[i] = a.m[i] * v[0] + a.m[4 + i] * v[1] + a.m[8 + i] * v[2] + a.m[12 + i] * v[3]; }

static std::vector<Mat> &stackNow() {
    std::vector<Mat> &s = O.stack[O.matrixMode == 0x1701 ? 1 : O.matrixMode == 0x1702 ? 2 + std::min(S.unit, OLD_UNITS - 1) : 0];
    if (s.empty()) s.emplace_back();
    return s;
}
static Mat &topOf(int i) { if (O.stack[i].empty()) O.stack[i].emplace_back(); return O.stack[i].back(); }
static void setMatrix(const Mat &m) { stackNow().back() = m; O.serial++; }
static void timesMatrix(const Mat &m) { Mat &t = stackNow().back(); t = mul(t, m); O.serial++; }
template <class T> static Mat matOf(const T *v) { Mat m; for (int i = 0; i < 16; i++) m.m[i] = (float)v[i]; return m; }

API void glMatrixMode(GLenum m) { REC(glMatrixMode(m)) O.matrixMode = m; }
API void glPushMatrix() { REC(glPushMatrix()) auto &s = stackNow(); if (s.size() < 128) { Mat t = s.back(); s.push_back(t); } else fail(0x503); }
API void glPopMatrix() { REC(glPopMatrix()) auto &s = stackNow(); if (s.size() > 1) s.pop_back(), O.serial++; else fail(0x504); }
API void glLoadIdentity() { REC(glLoadIdentity()) setMatrix(Mat()); }
static void loadMatrix(Mat m) { REC(loadMatrix(m)) setMatrix(m); }
static void multMatrix(Mat m) { REC(multMatrix(m)) timesMatrix(m); }
API void glLoadMatrixf(const GLfloat *v) { loadMatrix(matOf(v)); }
API void glLoadMatrixd(const GLdouble *v) { loadMatrix(matOf(v)); }
API void glMultMatrixf(const GLfloat *v) { multMatrix(matOf(v)); }
API void glMultMatrixd(const GLdouble *v) { multMatrix(matOf(v)); }
API void glLoadTransposeMatrixf(const GLfloat *v) { loadMatrix(turned(matOf(v))); }
API void glLoadTransposeMatrixd(const GLdouble *v) { loadMatrix(turned(matOf(v))); }
API void glMultTransposeMatrixf(const GLfloat *v) { multMatrix(turned(matOf(v))); }
API void glMultTransposeMatrixd(const GLdouble *v) { multMatrix(turned(matOf(v))); }
API void glTranslatef(GLfloat x, GLfloat y, GLfloat z) {
    REC(glTranslatef(x, y, z))
    float *m = stackNow().back().m;
    for (int i = 0; i < 4; i++) m[12 + i] += m[i] * x + m[4 + i] * y + m[8 + i] * z;
    O.serial++;
}
API void glTranslated(GLdouble x, GLdouble y, GLdouble z) { glTranslatef((float)x, (float)y, (float)z); }
API void glScalef(GLfloat x, GLfloat y, GLfloat z) {
    REC(glScalef(x, y, z))
    float *m = stackNow().back().m;
    for (int i = 0; i < 4; i++) m[i] *= x, m[4 + i] *= y, m[8 + i] *= z;
    O.serial++;
}
API void glScaled(GLdouble x, GLdouble y, GLdouble z) { glScalef((float)x, (float)y, (float)z); }
API void glRotatef(GLfloat angle, GLfloat x, GLfloat y, GLfloat z) {
    float l = sqrtf(x * x + y * y + z * z);
    if (l == 0) return;
    x /= l, y /= l, z /= l;
    double a = angle * M_PI / 180;
    float c = (float)cos(a), s = (float)sin(a), k = 1 - c;
    Mat r;
    float v[16] = {x * x * k + c, y * x * k + z * s, x * z * k - y * s, 0, x * y * k - z * s, y * y * k + c, y * z * k + x * s, 0, x * z * k + y * s, y * z * k - x * s, z * z * k + c, 0, 0, 0, 0, 1};
    memcpy(r.m, v, sizeof v);
    multMatrix(r);
}
API void glRotated(GLdouble a, GLdouble x, GLdouble y, GLdouble z) { glRotatef((float)a, (float)x, (float)y, (float)z); }
API void glOrtho(GLdouble l, GLdouble r, GLdouble b, GLdouble t, GLdouble n, GLdouble f) {
    if (l == r || b == t || n == f) return fail(GL_INVALID_VALUE);
    Mat m;
    m.m[0] = (float)(2 / (r - l)), m.m[5] = (float)(2 / (t - b)), m.m[10] = (float)(-2 / (f - n));
    m.m[12] = (float)(-(r + l) / (r - l)), m.m[13] = (float)(-(t + b) / (t - b)), m.m[14] = (float)(-(f + n) / (f - n));
    multMatrix(m);
}
API void glFrustum(GLdouble l, GLdouble r, GLdouble b, GLdouble t, GLdouble n, GLdouble f) {
    if (l == r || b == t || n == f || n <= 0 || f <= 0) return fail(GL_INVALID_VALUE);
    Mat m;
    memset(m.m, 0, sizeof m.m);
    m.m[0] = (float)(2 * n / (r - l)), m.m[5] = (float)(2 * n / (t - b)), m.m[8] = (float)((r + l) / (r - l)), m.m[9] = (float)((t + b) / (t - b));
    m.m[10] = (float)(-(f + n) / (f - n)), m.m[11] = -1, m.m[14] = (float)(-2 * f * n / (f - n));
    multMatrix(m);
}

// ---- fog, light, textures

static int countOf(GLenum what) {
    switch (what) {
        case 0x1200: case 0x1201: case 0x1202: case 0x1203: case 0x1600: case 0x1602: case 0xB66: case 0xB53: case 0x2201: case 0x2501: case 0x2502: return 4;
        case 0x1204: return 3;
        default: return 1;
    }
}
struct Four { float v[4] = {0, 0, 0, 0}; };
template <class T> static Four fourOf(GLenum what, const T *v, bool color) {
    Four f;
    for (int i = 0, n = countOf(what); i < n; i++) f.v[i] = color && n == 4 && sizeof(T) == 4 && !std::is_same<T, GLfloat>::value ? (float)(((double)v[i] * 2 + 1) / 4294967295.0) : (float)v[i];
    return f;
}
static void setFog(GLenum what, Four f) {
    REC(setFog(what, f))
    switch (what) {
        case 0xB62: O.fogDensity = f.v[0]; break;
        case 0xB63: O.fogStart = f.v[0]; break;
        case 0xB64: O.fogEnd = f.v[0]; break;
        case 0xB65: O.fogMode = (GLenum)f.v[0]; break;
        case 0xB66: memcpy(O.fogColor, f.v, 16); break;
        case 0x855A: O.fogDistance = (GLenum)f.v[0]; break;
    }
    O.serial++;
}
API void glFogf(GLenum what, GLfloat v) { setFog(what, {{v}}); }
API void glFogi(GLenum what, GLint v) { setFog(what, {{(float)v}}); }
API void glFogfv(GLenum what, const GLfloat *v) { setFog(what, fourOf(what, v, true)); }
API void glFogiv(GLenum what, const GLint *v) { setFog(what, fourOf(what, v, true)); }

static void setLight(int i, GLenum what, Four f) {
    REC(setLight(i, what, f))
    if (i < 0 || i >= LIGHTS) return;
    Light &l = O.light[i];
    switch (what) {
        case 0x1200: memcpy(l.ambient, f.v, 16); break;
        case 0x1201: memcpy(l.diffuse, f.v, 16); break;
        case 0x1203: times(topOf(0), f.v, l.position); break;  // where it is now, seen from the eye
        case 0x1207: l.fade[0] = f.v[0]; break;
        case 0x1208: l.fade[1] = f.v[0]; break;
        case 0x1209: l.fade[2] = f.v[0]; break;
    }
    O.serial++;
}
API void glLightf(GLenum l, GLenum what, GLfloat v) { setLight(l - 0x4000, what, {{v}}); }
API void glLighti(GLenum l, GLenum what, GLint v) { setLight(l - 0x4000, what, {{(float)v}}); }
API void glLightfv(GLenum l, GLenum what, const GLfloat *v) { setLight(l - 0x4000, what, fourOf(what, v, true)); }
API void glLightiv(GLenum l, GLenum what, const GLint *v) { setLight(l - 0x4000, what, fourOf(what, v, what != 0x1203)); }
static void setLightModel(GLenum what, Four f) { REC(setLightModel(what, f)) if (what == 0xB53) memcpy(O.sceneAmbient, f.v, 16), O.serial++; }
API void glLightModelf(GLenum what, GLfloat v) { setLightModel(what, {{v}}); }
API void glLightModeli(GLenum what, GLint v) { setLightModel(what, {{(float)v}}); }
API void glLightModelfv(GLenum what, const GLfloat *v) { setLightModel(what, fourOf(what, v, true)); }
API void glLightModeliv(GLenum what, const GLint *v) { setLightModel(what, fourOf(what, v, true)); }
static void setMaterial(GLenum face, GLenum what, Four f) {
    REC(setMaterial(face, what, f))
    if (face == GL_BACK) return;
    if (what == 0x1200 || what == 0x1602) memcpy(O.matAmbient, f.v, 16);
    if (what == 0x1201 || what == 0x1602) memcpy(O.matDiffuse, f.v, 16);
    if (what == 0x1600) memcpy(O.matEmission, f.v, 16);
    O.serial++;
}
API void glMaterialf(GLenum face, GLenum what, GLfloat v) { setMaterial(face, what, {{v}}); }
API void glMateriali(GLenum face, GLenum what, GLint v) { setMaterial(face, what, {{(float)v}}); }
API void glMaterialfv(GLenum face, GLenum what, const GLfloat *v) { setMaterial(face, what, fourOf(what, v, true)); }
API void glMaterialiv(GLenum face, GLenum what, const GLint *v) { setMaterial(face, what, fourOf(what, v, true)); }
API void glColorMaterial(GLenum face, GLenum mode) { REC(glColorMaterial(face, mode)) if (face != GL_BACK) O.materialMode = mode; }
API void glShadeModel(GLenum m) { REC(glShadeModel(m)) O.shade = m; }
API void glAlphaFunc(GLenum f, GLfloat ref) { REC(glAlphaFunc(f, ref)) O.alphaFunc = f, O.alphaRef = std::max(0.f, std::min(1.f, ref)), O.serial++; }

static void setEnv(GLenum target, GLenum what, Four f) {
    REC(setEnv(target, what, f))
    if (target != 0x2300 || S.unit >= OLD_UNITS) return;
    TexEnv &e = O.env[S.unit];
    uint16_t v = (uint16_t)f.v[0];
    switch (what) {
        case 0x2200: e.mode = v; break;
        case 0x2201: memcpy(e.color, f.v, 16), O.serial++; break;
        case 0x8571: e.rgb = v; break;
        case 0x8572: e.alpha = v; break;
        case 0x8573: e.scaleRgb = f.v[0]; break;
        case 0xD1C: e.scaleAlpha = f.v[0]; break;
        case 0x8580: case 0x8581: case 0x8582: e.srcRgb[what - 0x8580] = v; break;
        case 0x8588: case 0x8589: case 0x858A: e.srcAlpha[what - 0x8588] = v; break;
        case 0x8590: case 0x8591: case 0x8592: e.opRgb[what - 0x8590] = v; break;
        case 0x8598: case 0x8599: case 0x859A: e.opAlpha[what - 0x8598] = v; break;
    }
}
API void glTexEnvf(GLenum t, GLenum what, GLfloat v) { setEnv(t, what, {{v}}); }
API void glTexEnvi(GLenum t, GLenum what, GLint v) { setEnv(t, what, {{(float)v}}); }
API void glTexEnvfv(GLenum t, GLenum what, const GLfloat *v) { setEnv(t, what, fourOf(what, v, true)); }
API void glTexEnviv(GLenum t, GLenum what, const GLint *v) { setEnv(t, what, fourOf(what, v, true)); }
static void setGen(GLenum c, GLenum what, Four f) {
    REC(setGen(c, what, f))
    int i = c - 0x2000;
    if (i < 0 || i > 3 || S.unit >= OLD_UNITS) return;
    TexGen &g = O.gen[S.unit];
    if (what == 0x2500) g.mode[i] = (uint16_t)f.v[0];
    else if (what == 0x2501) memcpy(g.object[i], f.v, 16);
    else if (what == 0x2502) {
        // Seen from the eye, as the matrix stands now
        Mat m = turned(inverse(topOf(0)));
        times(m, f.v, g.eye[i]);
    }
    O.serial++;
}
API void glTexGeni(GLenum c, GLenum what, GLint v) { setGen(c, what, {{(float)v}}); }
API void glTexGenf(GLenum c, GLenum what, GLfloat v) { setGen(c, what, {{v}}); }
API void glTexGend(GLenum c, GLenum what, GLdouble v) { setGen(c, what, {{(float)v}}); }
API void glTexGenfv(GLenum c, GLenum what, const GLfloat *v) { setGen(c, what, fourOf(what, v, false)); }
API void glTexGendv(GLenum c, GLenum what, const GLdouble *v) { setGen(c, what, fourOf(what, v, false)); }
API void glTexGeniv(GLenum c, GLenum what, const GLint *v) { setGen(c, what, fourOf(what, v, false)); }

static bool *oldFlag(GLenum what) {
    int u = std::min(S.unit, OLD_UNITS - 1);
    switch (what) {
        case GL_TEXTURE_2D: return &O.tex2d[u];
        case 0xBC0: return &O.alphaOn;
        case 0xB60: return &O.fogOn;
        case 0xB50: return &O.lighting;
        case 0xB57: return &O.colorMaterial;
        case 0xBA1: return &O.normalize;
        case 0x803A: return &O.rescale;
        case 0xC60: case 0xC61: case 0xC62: case 0xC63: return &O.gen[u].on[what - 0xC60];
        default: return what >= 0x4000 && what < 0x4000 + LIGHTS ? &O.lightOn[what - 0x4000] : nullptr;
    }
}

// ---- glBegin, glVertex, glEnd

struct Corner { float p[4], n[3], t[2][4]; uint8_t c[4]; };
static std::vector<Corner> &corners = *new std::vector<Corner>;
static GLenum shapeNow;
static bool began;        // between glBegin and glEnd
static uint32_t given;    // inside of a list: which attributes were set, the others are the ones of the time it is called
static uint8_t byteOf(float f) { return (uint8_t)(std::max(0.f, std::min(1.f, f)) * 255 + 0.5f); }

static void setNow(int at, float a, float b, float c, float d) {
    if (recording) {
        given |= 1u << at;
        if (!began) record([=] { setNow(at, a, b, c, d); });
    }
    float *o = O.now[at];
    o[0] = a, o[1] = b, o[2] = c, o[3] = d;
    O.serial++;
}
static void corner(float x, float y, float z, float w) {
    if (!began) return;
    corners.emplace_back();
    Corner &c = corners.back();
    c.p[0] = x, c.p[1] = y, c.p[2] = z, c.p[3] = w;
    memcpy(c.n, O.now[AT_NORMAL], 12);
    memcpy(c.t, O.now[AT_TEX], sizeof c.t);
    for (int i = 0; i < 4; i++) c.c[i] = byteOf(O.now[AT_COLOR][i]);
}
API void glBegin(GLenum mode) { corners.clear(); shapeNow = mode; began = true; }
API void glEnd() {
    if (!began) return;
    began = false;
    if (corners.empty()) return;
    static Vao &v = *new Vao;
    auto set = [&](int at, int size, GLenum type, bool norm, const void *p) {
        Attribute &a = v.c[at];
        a.on = !recording || at == AT_VERTEX || (given >> at & 1);
        a.size = size, a.type = type, a.norm = norm, a.stride = sizeof(Corner), a.off = (uint64_t)p, a.buf = nullptr;
    };
    const Corner &f = corners[0];
    set(AT_VERTEX, 4, GL_FLOAT, false, f.p);
    set(AT_NORMAL, 3, GL_FLOAT, false, f.n);
    set(AT_COLOR, 4, GL_UNSIGNED_BYTE, true, f.c);
    set(AT_TEX, 4, GL_FLOAT, false, f.t[0]);
    set(AT_TEX + 1, 4, GL_FLOAT, false, f.t[1]);
    // The simplest shapes need no more corners than they have
    GLuint vao = S.vao;
    Vao *before = zeroVao;
    zeroVao = &v, S.vao = 0;
    glDrawArrays(shapeNow, 0, (GLsizei)corners.size());
    zeroVao = before, S.vao = vao;
}
#define V2(s, T) API void glVertex2##s(T x, T y) { corner((float)x, (float)y, 0, 1); } API void glVertex2##s##v(const T *v) { corner((float)v[0], (float)v[1], 0, 1); }
#define V3(s, T) API void glVertex3##s(T x, T y, T z) { corner((float)x, (float)y, (float)z, 1); } API void glVertex3##s##v(const T *v) { corner((float)v[0], (float)v[1], (float)v[2], 1); }
#define V4(s, T) API void glVertex4##s(T x, T y, T z, T w) { corner((float)x, (float)y, (float)z, (float)w); } API void glVertex4##s##v(const T *v) { corner((float)v[0], (float)v[1], (float)v[2], (float)v[3]); }
#define T1(s, T) API void glTexCoord1##s(T a) { setNow(AT_TEX, (float)a, 0, 0, 1); } API void glTexCoord1##s##v(const T *v) { setNow(AT_TEX, (float)v[0], 0, 0, 1); } \
    API void glMultiTexCoord1##s(GLenum u, T a) { texNow(u, (float)a, 0, 0, 1); } API void glMultiTexCoord1##s##v(GLenum u, const T *v) { texNow(u, (float)v[0], 0, 0, 1); }
#define T2(s, T) API void glTexCoord2##s(T a, T b) { setNow(AT_TEX, (float)a, (float)b, 0, 1); } API void glTexCoord2##s##v(const T *v) { setNow(AT_TEX, (float)v[0], (float)v[1], 0, 1); } \
    API void glMultiTexCoord2##s(GLenum u, T a, T b) { texNow(u, (float)a, (float)b, 0, 1); } API void glMultiTexCoord2##s##v(GLenum u, const T *v) { texNow(u, (float)v[0], (float)v[1], 0, 1); }
#define T3(s, T) API void glTexCoord3##s(T a, T b, T c) { setNow(AT_TEX, (float)a, (float)b, (float)c, 1); } API void glTexCoord3##s##v(const T *v) { setNow(AT_TEX, (float)v[0], (float)v[1], (float)v[2], 1); } \
    API void glMultiTexCoord3##s(GLenum u, T a, T b, T c) { texNow(u, (float)a, (float)b, (float)c, 1); } API void glMultiTexCoord3##s##v(GLenum u, const T *v) { texNow(u, (float)v[0], (float)v[1], (float)v[2], 1); }
#define T4(s, T) API void glTexCoord4##s(T a, T b, T c, T d) { setNow(AT_TEX, (float)a, (float)b, (float)c, (float)d); } API void glTexCoord4##s##v(const T *v) { setNow(AT_TEX, (float)v[0], (float)v[1], (float)v[2], (float)v[3]); } \
    API void glMultiTexCoord4##s(GLenum u, T a, T b, T c, T d) { texNow(u, (float)a, (float)b, (float)c, (float)d); } API void glMultiTexCoord4##s##v(GLenum u, const T *v) { texNow(u, (float)v[0], (float)v[1], (float)v[2], (float)v[3]); }
static void texNow(GLenum unit, float a, float b, float c, float d) { int u = unit - GL_TEXTURE0; if (u >= 0 && u < OLD_UNITS) setNow(AT_TEX + u, a, b, c, d); }
#define ALL(M) M(d, GLdouble) M(f, GLfloat) M(i, GLint) M(s, GLshort)
ALL(V2) ALL(V3) ALL(V4) ALL(T1) ALL(T2) ALL(T3) ALL(T4)
#define COLOR(s, T, max) \
    API void glColor3##s(T r, T g, T b) { setNow(AT_COLOR, (float)(r / max), (float)(g / max), (float)(b / max), 1); } API void glColor3##s##v(const T *v) { glColor3##s(v[0], v[1], v[2]); } \
    API void glColor4##s(T r, T g, T b, T a) { setNow(AT_COLOR, (float)(r / max), (float)(g / max), (float)(b / max), (float)(a / max)); } API void glColor4##s##v(const T *v) { glColor4##s(v[0], v[1], v[2], v[3]); } \
    API void glSecondaryColor3##s(T r, T g, T b) { setNow(AT_COLOR2, (float)(r / max), (float)(g / max), (float)(b / max), 1); } API void glSecondaryColor3##s##v(const T *v) { glSecondaryColor3##s(v[0], v[1], v[2]); }
COLOR(d, GLdouble, 1.0) COLOR(f, GLfloat, 1.f) COLOR(b, GLbyte, 127.f) COLOR(s, GLshort, 32767.f) COLOR(i, GLint, 2147483647.0) COLOR(ub, GLubyte, 255.f) COLOR(us, GLushort, 65535.f) COLOR(ui, GLuint, 4294967295.0)
#define NORMAL(s, T, max) API void glNormal3##s(T x, T y, T z) { setNow(AT_NORMAL, (float)(x / max), (float)(y / max), (float)(z / max), 1); } API void glNormal3##s##v(const T *v) { glNormal3##s(v[0], v[1], v[2]); }
NORMAL(d, GLdouble, 1.0) NORMAL(f, GLfloat, 1.f) NORMAL(b, GLbyte, 127.f) NORMAL(s, GLshort, 32767.f) NORMAL(i, GLint, 2147483647.0)
API void glFogCoordf(GLfloat f) { setNow(AT_FOG, f, 0, 0, 1); }
API void glFogCoordd(GLdouble f) { setNow(AT_FOG, (float)f, 0, 0, 1); }
API void glFogCoordfv(const GLfloat *f) { glFogCoordf(*f); }
API void glFogCoorddv(const GLdouble *f) { glFogCoordd(*f); }
API void glRectf(GLfloat a, GLfloat b, GLfloat c, GLfloat d) { glBegin(QUADS); corner(a, b, 0, 1), corner(c, b, 0, 1), corner(c, d, 0, 1), corner(a, d, 0, 1); glEnd(); }
API void glRectd(GLdouble a, GLdouble b, GLdouble c, GLdouble d) { glRectf((float)a, (float)b, (float)c, (float)d); }
API void glRecti(GLint a, GLint b, GLint c, GLint d) { glRectf((float)a, (float)b, (float)c, (float)d); }
API void glRects(GLshort a, GLshort b, GLshort c, GLshort d) { glRectf(a, b, c, d); }

// ---- arrays of the old kind

static int placeOf(GLenum array) {
    switch (array) {
        case 0x8074: return AT_VERTEX;
        case 0x8075: return AT_NORMAL;
        case 0x8076: return AT_COLOR;
        case 0x845E: return AT_COLOR2;
        case 0x8457: return AT_FOG;
        case 0x8078: return AT_TEX + O.client;
        default: return -1;
    }
}
API void glClientActiveTexture(GLenum t) { O.client = std::max(0, std::min<int>(t - GL_TEXTURE0, OLD_UNITS - 1)); }
API void glEnableClientState(GLenum a) { int i = placeOf(a); Vao *v = vaoNow(); if (v && i >= 0) v->c[i].on = true; }
API void glDisableClientState(GLenum a) { int i = placeOf(a); Vao *v = vaoNow(); if (v && i >= 0) v->c[i].on = false; }
static void oldPointer(int at, GLint size, GLenum type, bool norm, GLsizei stride, const void *p) { if (Vao *v = vaoNow()) setPointer(v->c[at], size, type, norm, false, stride, p); }
API void glVertexPointer(GLint n, GLenum type, GLsizei stride, const void *p) { oldPointer(AT_VERTEX, n, type, false, stride, p); }
API void glNormalPointer(GLenum type, GLsizei stride, const void *p) { oldPointer(AT_NORMAL, 3, type, true, stride, p); }
API void glColorPointer(GLint n, GLenum type, GLsizei stride, const void *p) { oldPointer(AT_COLOR, n, type, true, stride, p); }
API void glSecondaryColorPointer(GLint n, GLenum type, GLsizei stride, const void *p) { oldPointer(AT_COLOR2, n, type, true, stride, p); }
API void glFogCoordPointer(GLenum type, GLsizei stride, const void *p) { oldPointer(AT_FOG, 1, type, false, stride, p); }
API void glTexCoordPointer(GLint n, GLenum type, GLsizei stride, const void *p) { oldPointer(AT_TEX + O.client, n, type, false, stride, p); }

// Everything of a vertex one after the other in one block. Classic before the Tessellator of later draws like this
API void glInterleavedArrays(GLenum format, GLsizei stride, const void *pointer) {
    // floats of texture, parts of colour and whether they are bytes, floats of normal and of place: GL_V2F and on
    static const struct { int t, c, bytes, n, v; } kinds[] = {
        {0, 0, 0, 0, 2}, {0, 0, 0, 0, 3}, {0, 4, 1, 0, 2}, {0, 4, 1, 0, 3}, {0, 3, 0, 0, 3}, {0, 0, 0, 3, 3}, {0, 4, 0, 3, 3},
        {2, 0, 0, 0, 3}, {4, 0, 0, 0, 4}, {2, 4, 1, 0, 3}, {2, 3, 0, 0, 3}, {2, 0, 0, 3, 3}, {2, 4, 0, 3, 3}, {4, 4, 0, 3, 4}};
    if (format < 0x2A20 || format > 0x2A2D) { fail(0x500); return; }
    const auto &k = kinds[format - 0x2A20];
    int colour = k.bytes ? 4 : k.c * 4;
    if (!stride) stride = k.t * 4 + colour + k.n * 4 + k.v * 4;
    const char *p = (const char *)pointer;
    auto use = [](GLenum array, bool on) { if (on) glEnableClientState(array); else glDisableClientState(array); };
    use(0x8078, k.t), use(0x8076, k.c), use(0x8075, k.n), use(0x8074, true);
    if (k.t) glTexCoordPointer(k.t, GL_FLOAT, stride, p);
    p += k.t * 4;
    if (k.c) glColorPointer(k.c, k.bytes ? GL_UNSIGNED_BYTE : GL_FLOAT, stride, p);
    p += colour;
    if (k.n) glNormalPointer(GL_FLOAT, stride, p);
    p += k.n * 4;
    glVertexPointer(k.v, GL_FLOAT, stride, p);
}

static int bytesOf(const Attribute &a) {
    if (a.type == GL_INT_2_10_10_10_REV || a.type == GL_UNSIGNED_INT_2_10_10_10_REV) return 4;
    return a.size * (a.type == GL_BYTE || a.type == GL_UNSIGNED_BYTE ? 1 : a.type == GL_SHORT || a.type == GL_UNSIGNED_SHORT || a.type == GL_HALF_FLOAT ? 2 : a.type == GL_DOUBLE ? 8 : 4);
}
static const uint8_t *memoryOf(const Attribute &a) { return a.buf ? a.buf->p ? a.buf->p + a.off : nullptr : (const uint8_t *)a.off; }
// One attribute of one corner as four numbers
static void fetch(const Attribute &a, int64_t i, float *o) {
    o[0] = o[1] = o[2] = 0, o[3] = 1;
    const uint8_t *p = memoryOf(a);
    if (!p) return;
    p += i * a.stride;
    for (int k = 0; k < a.size; k++) switch (a.type) {
        case GL_FLOAT: memcpy(&o[k], p + k * 4, 4); break;
        case GL_DOUBLE: { double d; memcpy(&d, p + k * 8, 8); o[k] = (float)d; break; }
        case GL_UNSIGNED_BYTE: o[k] = a.norm ? p[k] / 255.f : p[k]; break;
        case GL_BYTE: o[k] = a.norm ? std::max(-1.f, ((const int8_t *)p)[k] / 127.f) : ((const int8_t *)p)[k]; break;
        case GL_SHORT: { int16_t s; memcpy(&s, p + k * 2, 2); o[k] = a.norm ? std::max(-1.f, s / 32767.f) : s; break; }
        case GL_UNSIGNED_SHORT: { uint16_t s; memcpy(&s, p + k * 2, 2); o[k] = a.norm ? s / 65535.f : s; break; }
        case GL_INT: { int32_t s; memcpy(&s, p + k * 4, 4); o[k] = (float)s; break; }
        case GL_UNSIGNED_INT: { uint32_t s; memcpy(&s, p + k * 4, 4); o[k] = (float)s; break; }
        case GL_HALF_FLOAT: { uint16_t s; memcpy(&s, p + k * 2, 2); o[k] = halfToFloat(s); break; }
    }
}

// The arrays of a draw: the ones with a number first, the old ones where those are off. Corners from..from+n-1 become 0..n-1,
// and what lies in the game's own memory goes to the GPU
static bool gather(const Vao *v, int64_t from, int64_t n, Vao &m) {
    static Buf *own = new Buf[ATTRIBUTES];
    uint32_t left = 0;
    bool any = false;
    for (int i = 0; i < ATTRIBUTES; i++) {
        Attribute &a = m.a[i];
        a = v->a[i].on ? v->a[i] : v->c[i];
        if (!a.on) continue;
        if (a.buf) {
            if (!a.divisor) a.off += from * a.stride;
            any = true;
        } else if (a.off > 4096) left |= 1u << i;
        else a.on = false;
    }
    int k = 0;
    while (left) {
        const Attribute f = m.a[__builtin_ctz(left)];
        uint32_t group = 0;
        uint64_t low = f.off, end = 0;
        for (int i = 0; i < ATTRIBUTES; i++) if ((left >> i & 1) && m.a[i].stride == f.stride && m.a[i].off < low && f.off - m.a[i].off < (uint64_t)f.stride) low = m.a[i].off;
        for (int i = 0; i < ATTRIBUTES; i++) if ((left >> i & 1) && m.a[i].stride == f.stride && m.a[i].off >= low && m.a[i].off - low < (uint64_t)f.stride) {
            group |= 1u << i;
            end = std::max(end, m.a[i].off - low + bytesOf(m.a[i]));
        }
        // Metal wants every start on four bytes and every step a multiple of four, and knows no doubles
        bool odd = f.stride % 4 != 0;
        for (int i = 0; i < ATTRIBUTES; i++) if (group >> i & 1) odd |= m.a[i].type == GL_DOUBLE || (m.a[i].off - low) % 4 != 0;
        Buf *b = &own[k++];
        if (odd) {
            Attribute a = f;
            group = 1u << __builtin_ctz(left);
            Room r = room(n * 16, 16);
            a.off += from * a.stride;
            for (int64_t i = 0; i < n; i++) fetch(a, i, (float *)(r.p + i * 16));
            b->b = r.b, b->p = (uint8_t *)r.b.contents, b->size = b->cap = r.b.length;
            Attribute &o = m.a[__builtin_ctz(left)];
            o.type = GL_FLOAT, o.size = 4, o.stride = 16, o.norm = false, o.off = r.off, o.buf = b;
        } else {
            uint64_t bytes = (n - 1) * f.stride + end;
            Room r = room(bytes, 16);
            memcpy(r.p, (const uint8_t *)low + from * f.stride, bytes);
            b->b = r.b, b->p = (uint8_t *)r.b.contents, b->size = b->cap = r.b.length;
            for (int i = 0; i < ATTRIBUTES; i++) if (group >> i & 1) m.a[i].off = r.off + (m.a[i].off - low), m.a[i].buf = b;
        }
        left &= ~group;
        any = true;
    }
    m.dirty = true;
    return any;
}
static bool hasClient(const Vao *v) {
    for (int i = 0; i < ATTRIBUTES; i++) if (v->a[i].on ? !v->a[i].buf : v->c[i].on && !v->c[i].buf) return true;
    return false;
}

// ---- the shaders that OpenGL had built in

struct UnitKey { uint16_t on, mode, rgb, alpha, srcRgb[3], srcAlpha[3], opRgb[3], opAlpha[3], scale[2], gen[4]; };
struct FixKey { UnitKey u[OLD_UNITS]; uint16_t alpha, fog, fogDistance, light, lights, colorMaterial, normalize, line, point, ints, uints, look; };

static std::string str(int i) { return std::to_string(i); }

static std::string argument(uint16_t src, uint16_t op, int unit, uint32_t on, bool alpha) {
    std::string s = src == 0x1702 ? "t" + str(unit) : src == 0x8576 ? "cm_env" + str(unit) : src == 0x8577 ? "v_color" : src == 0x8578 ? "c"
                    : src >= GL_TEXTURE0 && src < GL_TEXTURE0 + OLD_UNITS && (on >> (src - GL_TEXTURE0) & 1) ? "t" + str(src - GL_TEXTURE0) : "vec4(0.0, 0.0, 0.0, 1.0)";
    if (alpha) return op == 0x303 ? "(1.0 - " + s + ".a)" : s + ".a";
    return op == 0x301 ? "(vec3(1.0) - " + s + ".rgb)" : op == 0x302 ? "vec3(" + s + ".a)" : op == 0x303 ? "vec3(1.0 - " + s + ".a)" : s + ".rgb";
}
static std::string combine(uint16_t f, const std::string &a, const std::string &b, const std::string &c, const char *half) {
    switch (f) {
        case 0x1E01: return a;
        case 0x104: return a + " + " + b;
        case 0x8574: return a + " + " + b + " - " + half;
        case 0x8575: return "mix(" + b + ", " + a + ", " + c + ")";
        case 0x84E7: return a + " - " + b;
        case 0x86AE: case 0x86AF: return "vec3(4.0 * dot(" + a + " - 0.5, " + b + " - 0.5))";
        default: return a + " * " + b;
    }
}

static Prog *packChoose(Vao *m, GLenum mode, int count, bool line, bool point);
static void packConstants(float (*c)[4]);
static void packGive(Prog *p);
static void packJitter(float *o);
static const char *const PACK_LINEAR = "    c.rgb = c.rgb * (c.rgb * (c.rgb * 0.305306 + 0.682171) + 0.012523)";

static Prog *makeFixed(const FixKey &k) {
    std::string v = "#version 330 core\nin vec4 cm_vertex;\nin vec4 cm_color;\nuniform mat4 cm_ModelViewProjectionMatrix;\nout vec4 v_color;\n";
    std::string f = "#version 330 core\nin vec4 v_color;\nout vec4 cm_result;\n";
    std::string vm, fm = "    vec4 c = v_color;\n";
    uint32_t on = 0;
    bool eye = k.light || k.fog || k.look >= 2, normal = k.light;
    for (int u = 0; u < OLD_UNITS; u++) if (k.u[u].on) {
        on |= 1u << u;
        for (int g : k.u[u].gen) eye |= g == 0x2400 || g == 0x2402, normal |= g == 0x2402;
    }
    if (eye) v += "uniform mat4 cm_ModelViewMatrix;\n", vm += "    vec4 e = cm_ModelViewMatrix * pos;\n";
    if (normal) {
        v += "in vec3 cm_normal;\nuniform mat3 cm_NormalMatrix;\n";
        vm += k.normalize ? "    vec3 n = normalize(cm_NormalMatrix * cm_normal);\n" : "    vec3 n = cm_NormalMatrix * cm_normal;\n";
    }
    if (k.light) {
        bool ca = k.colorMaterial == 0x1200 || k.colorMaterial == 0x1602, cd = k.colorMaterial == 0x1201 || k.colorMaterial == 0x1602, ce = k.colorMaterial == 0x1600;
        v += "uniform vec4 cm_SceneAmbient, cm_MatAmbient, cm_MatDiffuse, cm_MatEmission;\n";
        vm += std::string("    vec4 ma = ") + (ca ? "cm_color" : "cm_MatAmbient") + ", md = " + (cd ? "cm_color" : "cm_MatDiffuse") + ";\n    vec3 l = " + (ce ? "cm_color" : "cm_MatEmission") + ".rgb + cm_SceneAmbient.rgb * ma.rgb;\n";
        for (int i = 0; i < LIGHTS; i++) if (k.lights >> i & 1) {
            std::string n = str(i);
            v += "uniform vec4 cm_LightAmbient" + n + ", cm_LightDiffuse" + n + ", cm_LightPosition" + n + ", cm_LightFade" + n + ";\n";
            vm += "    {\n        vec3 d = cm_LightPosition" + n + ".xyz;\n        float a = 1.0;\n        if (cm_LightPosition" + n + ".w != 0.0) {\n            d = d / cm_LightPosition" + n + ".w - e.xyz / e.w;\n            float r = length(d);\n"
                  "            a = 1.0 / (cm_LightFade" + n + ".x + r * (cm_LightFade" + n + ".y + r * cm_LightFade" + n + ".z));\n        }\n"
                  "        l += a * (cm_LightAmbient" + n + ".rgb * ma.rgb + max(dot(n, normalize(d)), 0.0) * cm_LightDiffuse" + n + ".rgb * md.rgb);\n    }\n";
        }
        vm += "    v_color = clamp(vec4(l, md.a), 0.0, 1.0);\n";
    } else vm += "    v_color = clamp(cm_color, 0.0, 1.0);\n";
    if (k.fog) {
        v += "out float v_fog;\n", f += "in float v_fog;\nuniform vec4 cm_FogColor, cm_FogRange;\n";
        vm += k.fogDistance == 0x855B ? "    v_fog = length(e.xyz);\n" : "    v_fog = abs(e.z);\n";
    }
    for (int u = 0; u < OLD_UNITS; u++) if (on >> u & 1) {
        std::string n = str(u);
        const UnitKey &q = k.u[u];
        v += "in vec4 cm_tex" + n + ";\nuniform mat4 cm_tm" + n + ";\nout vec3 v_tex" + n + ";\n";
        f += "in vec3 v_tex" + n + ";\nuniform sampler2D cm_s" + n + ";\n";
        vm += "    {\n        vec4 q = cm_tex" + n + ";\n";
        for (int i = 0; i < 4; i++) if (q.gen[i]) {
            std::string o = std::string("        q.") + "xyzw"[i] + " = ", at = n + str(i);
            if (q.gen[i] == 0x2401) v += "uniform vec4 cm_go" + at + ";\n", vm += o + "dot(pos, cm_go" + at + ");\n";
            else if (q.gen[i] == 0x2400) v += "uniform vec4 cm_ge" + at + ";\n", vm += o + "dot(e, cm_ge" + at + ");\n";
            else if (q.gen[i] == 0x2402) vm += "        { vec3 r = reflect(normalize(e.xyz), n); r.z += 1.0; " + o + "r." + "xyzz"[i] + " / (2.0 * length(r)) + 0.5; }\n";
        }
        vm += "        q = cm_tm" + n + " * q;\n        v_tex" + n + " = q.xyw;\n    }\n";
        fm += "    vec4 t" + n + " = texture(cm_s" + n + ", v_tex" + n + ".xy / v_tex" + n + ".z);\n";
    }
    for (int u = 0; u < OLD_UNITS; u++) if (on >> u & 1) {
        const UnitKey &q = k.u[u];
        std::string t = "t" + str(u), env = "cm_env" + str(u);
        bool uses = q.mode == GL_BLEND;
        if (q.mode == 0x8570) for (int i = 0; i < 3; i++) uses |= q.srcRgb[i] == 0x8576 || q.srcAlpha[i] == 0x8576;
        if (uses) f += "uniform vec4 " + env + ";\n";
        switch (q.mode) {
            case 0x1E01: fm += "    c = " + t + ";\n"; break;
            case 0x2101: fm += "    c.rgb = mix(c.rgb, " + t + ".rgb, " + t + ".a);\n"; break;
            case GL_BLEND: fm += "    c = vec4(mix(c.rgb, " + env + ".rgb, " + t + ".rgb), c.a * " + t + ".a);\n"; break;
            case 0x104: fm += "    c = vec4(min(c.rgb + " + t + ".rgb, vec3(1.0)), c.a * " + t + ".a);\n"; break;
            case 0x8570: {
                std::string rgb[3], a[3];
                for (int i = 0; i < 3; i++) rgb[i] = argument(q.srcRgb[i], q.opRgb[i], u, on, false), a[i] = argument(q.srcAlpha[i], q.opAlpha[i], u, on, true);
                fm += "    c = clamp(vec4((" + combine(q.rgb, rgb[0], rgb[1], rgb[2], "vec3(0.5)") + ") * " + str(q.scale[0]) + ".0, (" + combine(q.alpha, a[0], a[1], a[2], "0.5") + ") * " + str(q.scale[1]) + ".0), 0.0, 1.0);\n";
                break;
            }
            default: fm += "    c *= " + t + ";\n";
        }
    }
    // Before the alpha test and the fog: far water fades like everything else
    std::string move;
    if (k.look) v += "uniform vec4 cm_Look;\n";
    if (k.look == 1) {
        // The upper ends of plants sway: flowers, saplings, mushrooms, grass, reeds and wheat in the picture of all blocks
        move = "    {\n        vec2 at = cm_tex0.xy * 16.0;\n        vec2 t = floor(at + 0.001);\n"
               "        bool top = fract(at.y + 0.001) < 0.02 && at.x >= 0.0 && at.x <= 16.0 && at.y >= 0.0 && at.y < 15.5;\n"
               "        bool plant = t.y == 0.0 && (t.x == 12.0 || t.x == 13.0 || t.x == 15.0) || t.y == 1.0 && (t.x == 12.0 || t.x == 13.0)\n"
               "            || t.y == 2.0 && t.x == 7.0 || t.y == 3.0 && (t.x == 7.0 || t.x == 8.0) || t.y == 4.0 && t.x == 9.0 || t.y == 5.0 && t.x >= 8.0;\n"
               "        if (top && plant) {\n"
               "            pos.x += 0.07 * sin(cm_Look.x * 1.8 + pos.x * 0.7853982 + pos.z * 1.1780972);\n"
               "            pos.z += 0.05 * sin(cm_Look.x * 1.3 + pos.z * 0.7853982 + pos.x * 0.3926991);\n        }\n    }\n";
    }
    if (k.look == 2) {
        std::string water = lookAtlas == 2 ? "at.x >= 14.0 && at.x <= 15.0 && at.y >= 0.0 && at.y <= 1.0" : "at.x >= 13.0 && at.x <= 16.0 && at.y >= 12.0 && at.y <= 14.0";
        std::string varyings = "vec3 v_eye;\n#v vec3 v_obj;\n#v vec3 v_up;\n#v vec3 v_east;\n#v vec3 v_north;\n#v vec3 v_sun;\n#v vec2 v_uv;\n#v vec2 v_time;\n";
        for (const char *way : {"out ", "in "}) {
            std::string s = way + varyings;
            for (size_t at; (at = s.find("#v ")) != std::string::npos;) s.replace(at, 3, way);
            (*way == 'o' ? v : f) += s;
        }
        move = "    {\n        vec2 at = cm_tex0.xy * 16.0;\n        if (" + water + " && fract(pos.y) > 0.01 && fract(pos.y) < 0.99)\n"
               "            pos.y += 0.03 * (sin(cm_Look.x * 1.7 + pos.x * 0.7853982 + pos.z * 0.3926991) + sin(cm_Look.x * 2.3 + pos.z * 1.5707963));\n    }\n";
        vm += "    v_eye = e.xyz;\n    v_obj = pos.xyz;\n    v_uv = cm_tex0.xy;\n    v_time = cm_Look.xy;\n    v_east = normalize(cm_ModelViewMatrix[0].xyz);\n"
              "    v_up = normalize(cm_ModelViewMatrix[1].xyz);\n    v_north = normalize(cm_ModelViewMatrix[2].xyz);\n"
              "    v_sun = normalize(mat3(cm_ModelViewMatrix) * vec3(0.46, 0.78, 0.42));\n";
        std::string horizon = k.fog ? "cm_FogColor.rgb" : "vec3(0.70, 0.82, 1.0)";
        fm += "    {\n        vec3 flatness = normalize(cross(dFdx(v_eye), dFdy(v_eye)));\n        vec2 at = v_uv * 16.0;\n"
              "        if (" + water + " && c.b > c.r * 1.3 && abs(dot(flatness, v_up)) > 0.75) {\n"
              "            vec2 w = v_obj.xz;\n            float t = v_time.x;\n"
              "            vec2 slope = 0.050 * cos(dot(w, vec2(1.1780972, 0.3926991)) + t * 1.9) * vec2(0.95, 0.32)\n"
              "                       + 0.045 * cos(dot(w, vec2(0.3926991, -0.7853982)) + t * 1.4) * vec2(0.45, -0.89)\n"
              "                       + 0.032 * cos(dot(w, vec2(1.9634954, 1.1780972)) + t * 2.8) * vec2(0.86, 0.51)\n"
              "                       + 0.022 * cos(dot(w, vec2(-0.7853982, 2.7488936)) + t * 3.3) * vec2(-0.27, 0.96);\n"
              "            vec3 n = normalize(v_up - slope.x * v_east - slope.y * v_north);\n            vec3 to = normalize(-v_eye);\n"
              "            float mirror = pow(1.0 - clamp(abs(dot(n, to)), 0.0, 1.0), 4.0);\n            vec3 r = reflect(-to, n);\n"
              "            vec3 horizon = " + horizon + ";\n            vec3 sky = mix(horizon, horizon * vec3(0.45, 0.62, 0.95), clamp(dot(r, v_up) * 1.6, 0.0, 1.0));\n"
              "            float open = clamp(v_color.r * 1.25, 0.0, 1.0);\n"
              "            float glint = pow(max(dot(r, v_sun), 0.0), 120.0) * 1.5 * v_time.y * open;\n"
              "            c.rgb = mix(c.rgb * vec3(0.62, 0.82, 1.0), sky * open, clamp(0.10 + mirror, 0.0, 0.82)) + glint * vec3(1.0, 0.92, 0.70);\n"
              "            c.a = clamp(mix(c.a, 0.96, mirror) + glint, 0.0, 1.0);\n        }\n    }\n";
    }
    if (k.alpha) {
        static const char *const no[] = {"true", "c.a >= cm_AlphaRef", "c.a != cm_AlphaRef", "c.a > cm_AlphaRef", "c.a <= cm_AlphaRef", "c.a == cm_AlphaRef", "c.a < cm_AlphaRef"};
        f += "uniform float cm_AlphaRef;\n";
        fm += std::string("    if (") + no[std::min<int>(k.alpha - GL_NEVER, 6)] + ") discard;\n";
    }
    // Into the pictures of the Crystall shader, which hold light and not colors
    if (k.look == 3) fm += std::string(PACK_LINEAR) + ";\n";
    if (k.look == 5) fm += std::string(PACK_LINEAR) + " * 1.6;\n";
    if (k.fog) {
        fm += k.fog == GL_LINEAR ? "    float g = (cm_FogRange.y - v_fog) * cm_FogRange.w;\n" : k.fog == 0x800 ? "    float g = exp(-cm_FogRange.z * v_fog);\n" : "    float g = cm_FogRange.z * v_fog;\n    g = exp(-g * g);\n";
        fm += "    c.rgb = mix(cm_FogColor.rgb, c.rgb, clamp(g, 0.0, 1.0));\n";
    }
    if (k.line) {
        v += "in vec4 cm_line;\nuniform vec4 cm_View;\n";
        vm += "    vec4 other = cm_ModelViewProjectionMatrix * vec4(pos.xyz + cm_line.xyz, 1.0);\n    vec2 way = (other.xy / other.w - gl_Position.xy / gl_Position.w) * cm_View.xy;\n"
              "    float len = length(way);\n    way = len > 0.0 ? way / len : vec2(1.0, 0.0);\n    gl_Position.xy += vec2(-way.y, way.x) * cm_line.w * cm_View.z / cm_View.xy * gl_Position.w;\n";
    }
    if (k.point) v += "uniform vec4 cm_View;\n", vm += "    gl_PointSize = cm_View.w;\n";
    if (k.look >= 3) v += "uniform mat4 cm_ProjectionMatrix;\n";
    v += "void main() {\n    vec4 pos = cm_vertex;\n" + move + "    gl_Position = cm_ModelViewProjectionMatrix * pos;\n" + vm;
    // A little nearer to the eye than what lies under it, and half a pixel to the side like everything else
    if (k.look >= 3) v += k.line ? "    gl_Position.xy += cm_Look.zw * gl_Position.w;\n" : "    gl_Position = cm_ProjectionMatrix * vec4(e.xyz * 0.999, e.w);\n    gl_Position.xy += cm_Look.zw * gl_Position.w;\n";
    v += "}\n";
    f += "void main() {\n" + fm + "    cm_result = c;\n}\n";
    Prog *p = new Prog;
    p->vs = v, p->fs = f;
    p->opt.inputs = {{"cm_vertex", AT_VERTEX}, {"cm_line", AT_LINE}, {"cm_normal", AT_NORMAL}, {"cm_color", AT_COLOR}};
    for (int u = 0; u < OLD_UNITS; u++) p->opt.inputs["cm_tex" + str(u)] = AT_TEX + u;
    for (auto &in : p->opt.inputs) if (k.ints >> in.second & 1) p->opt.casts[in.first] = glsl::INT;
        else if (k.uints >> in.second & 1) p->opt.casts[in.first] = glsl::UINT;
    if (!link(p)) { LOG(@"a shader of the old kind: %s\n%s\n%s", p->log.c_str(), v.c_str(), f.c_str()); return p; }
    for (size_t i = 0; i < p->g.samplers.size(); i++) p->units[i][0] = atoi(p->g.samplers[i].name.c_str() + 4);
    return p;
}

static Prog *fixedFor(const Vao *m, bool line, bool point) {
    static FixKey k, last;
    static Prog *lastProg;
    memset(&k, 0, sizeof k);
    for (int u = 0; u < OLD_UNITS; u++) {
        if (!O.tex2d[u]) continue;
        // Without a picture a texture is as good as switched off
        auto b = S.tex[u].find(GL_TEXTURE_2D);
        Tex *t = b == S.tex[u].end() || !b->second ? nullptr : find(texs, b->second);
        if (!t || t->w < 1) continue;
        UnitKey &q = k.u[u];
        const TexEnv &e = O.env[u];
        q.on = 1, q.mode = e.mode;
        if (e.mode == 0x8570) {
            q.rgb = e.rgb, q.alpha = e.alpha, q.scale[0] = (uint16_t)e.scaleRgb, q.scale[1] = (uint16_t)e.scaleAlpha;
            memcpy(q.srcRgb, e.srcRgb, sizeof q.srcRgb), memcpy(q.srcAlpha, e.srcAlpha, sizeof q.srcAlpha), memcpy(q.opRgb, e.opRgb, sizeof q.opRgb), memcpy(q.opAlpha, e.opAlpha, sizeof q.opAlpha);
        }
        for (int i = 0; i < 4; i++) if (O.gen[u].on[i]) q.gen[i] = O.gen[u].mode[i];
    }
    if (O.alphaOn && O.alphaFunc != GL_ALWAYS) k.alpha = O.alphaFunc;
    if (O.fogOn && !packFixed) k.fog = O.fogMode, k.fogDistance = O.fogDistance;
    if (O.lighting) {
        k.light = 1, k.normalize = O.normalize || O.rescale, k.colorMaterial = O.colorMaterial ? O.materialMode : 0;
        for (int i = 0; i < LIGHTS; i++) k.lights |= O.lightOn[i] << i;
    }
    k.line = line, k.point = point;
    // The blocks of the world, for swaying plants and moving water: unlit, in the view, with the square picture of all blocks
    if (packFixed) k.look = packFixed;
    else if (lookAtlas && !pack && !line && !point && !O.lighting && S.depthTest && k.u[0].on && topOf(1).m[11] < -0.5f) {
        auto b = S.tex[0].find(GL_TEXTURE_2D);
        Tex *t = b == S.tex[0].end() || !b->second ? nullptr : find(texs, b->second);
        if (t && t->w == t->h && t->w % 256 == 0) k.look = S.blendOn & 1 ? 2 : 1;
    }
    // A shader wants to know whether it gets whole numbers
    for (int i = 0; i < ATTRIBUTES; i++) if (m->a[i].on && whole(m->a[i].type, m->a[i].norm)) (isSigned(m->a[i].type) ? k.ints : k.uints) |= 1 << i;
    if (lastProg && !memcmp(&k, &last, sizeof k)) return lastProg;
    static std::unordered_map<std::string, Prog *> &all = *new std::unordered_map<std::string, Prog *>;
    Prog *&p = all[std::string((const char *)&k, sizeof k)];
    if (!p) p = makeFixed(k);
    last = k;
    return lastProg = p;
}

// The numbers behind gl_ModelViewMatrix and the others, for the shaders above and for old ones of the game
static const char *const BUILTIN[] = {"cm_ModelViewProjectionMatrix", "cm_ModelViewMatrix", "cm_ProjectionMatrix", "cm_NormalMatrix", "cm_ModelViewMatrixInverse", "cm_ProjectionMatrixInverse",
    "cm_ModelViewProjectionMatrixInverse", "cm_ModelViewMatrixTranspose", "cm_ProjectionMatrixTranspose", "cm_TextureMatrix", "cm_AlphaRef", "cm_FogColor", "cm_FogRange", "cm_Fog.color", "cm_Fog.density",
    "cm_Fog.start", "cm_Fog.end", "cm_Fog.scale", "cm_SceneAmbient", "cm_MatAmbient", "cm_MatDiffuse", "cm_MatEmission", "cm_View", "cm_LightModel.ambient", "cm_Look"};
static void giveNumbers(Prog *p) {
    if (!p->looked) {
        p->looked = true;
        for (size_t i = 0; i < p->g.uniforms.size(); i++) {
            const std::string &n = p->g.uniforms[i].name;
            if (n.rfind("cm_", 0)) continue;
            int what = -1, a = 0;
            for (int b = 0; b < (int)(sizeof BUILTIN / sizeof *BUILTIN); b++) if (n == BUILTIN[b]) what = b;
            char part[16] = "";
            if (what < 0) {
                if (sscanf(n.c_str(), "cm_tm%d", &a) == 1) what = 100;
                else if (sscanf(n.c_str(), "cm_env%d", &a) == 1) what = 101;
                else if (sscanf(n.c_str(), "cm_go%d", &a) == 1) what = 102;
                else if (sscanf(n.c_str(), "cm_ge%d", &a) == 1) what = 103;
                else if (sscanf(n.c_str(), "cm_LightAmbient%d", &a) == 1) what = 104;
                else if (sscanf(n.c_str(), "cm_LightDiffuse%d", &a) == 1) what = 105;
                else if (sscanf(n.c_str(), "cm_LightPosition%d", &a) == 1) what = 106;
                else if (sscanf(n.c_str(), "cm_LightFade%d", &a) == 1) what = 107;
                else if (sscanf(n.c_str(), "cm_LightSource[%d].%15s", &a, part) == 2) what = !strcmp(part, "ambient") ? 104 : !strcmp(part, "diffuse") ? 105 : !strcmp(part, "position") ? 106 : -1;
            }
            if (what >= 0) p->builtin.push_back({p->firstPlace[i], what, a});
        }
    }
    float view[4] = {(float)std::max(1, S.viewport[2]), (float)std::max(1, S.viewport[3]), O.lineWidth, O.pointSize};
    static float viewWas[4];
    if (memcmp(view, viewWas, 16)) memcpy(viewWas, view, 16), O.serial++;
    if (p->builtin.empty() || p->given == O.serial) return;
    p->given = O.serial;
    const Mat &mv = topOf(0);
    Mat pr = topOf(1);
    // The hand is always in front: it gets a small part of the depth for itself
    if (packPhase == 3 && !packInside) for (int i = 2; i < 16; i += 4) pr.m[i] *= 0.125f;
    static Mat mvp;
    static uint64_t made;
    if (made != O.serial) mvp = mul(pr, mv), made = O.serial;
    auto mat = [&](int at, const Mat &m) { put(p, at, glsl::FLOAT, 4, 4, 1, m.m, false); };
    auto vec = [&](int at, const float *v, int n) { put(p, at, glsl::FLOAT, n, 1, 1, v, false); };
    float range = O.fogEnd - O.fogStart, scale = range != 0 ? 1 / range : 0;
    for (auto &b : p->builtin) switch (b.what) {
        case 0: mat(b.place, mvp); break;
        case 1: mat(b.place, mv); break;
        case 2: mat(b.place, pr); break;
        case 3: {
            Mat i = inverse(mv);
            float n[9] = {i.m[0], i.m[4], i.m[8], i.m[1], i.m[5], i.m[9], i.m[2], i.m[6], i.m[10]};
            put(p, b.place, glsl::FLOAT, 3, 3, 1, n, false);
            break;
        }
        case 4: mat(b.place, inverse(mv)); break;
        case 5: mat(b.place, inverse(pr)); break;
        case 6: mat(b.place, inverse(mvp)); break;
        case 7: mat(b.place, turned(mv)); break;
        case 8: mat(b.place, turned(pr)); break;
        case 9: for (int u = 0; u < OLD_UNITS; u++) mat(b.place + u, topOf(2 + (p->pack && u == 1 && packLamp == 2 ? 2 : u))); break;
        case 10: vec(b.place, &O.alphaRef, 1); break;
        case 11: case 13: vec(b.place, O.fogColor, 4); break;
        case 12: { float r[4] = {O.fogStart, O.fogEnd, O.fogDensity, scale}; vec(b.place, r, 4); break; }
        case 14: vec(b.place, &O.fogDensity, 1); break;
        case 15: vec(b.place, &O.fogStart, 1); break;
        case 16: vec(b.place, &O.fogEnd, 1); break;
        case 17: vec(b.place, &scale, 1); break;
        case 18: case 23: vec(b.place, O.sceneAmbient, 4); break;
        case 19: vec(b.place, O.matAmbient, 4); break;
        case 20: vec(b.place, O.matDiffuse, 4); break;
        case 21: vec(b.place, O.matEmission, 4); break;
        case 22: vec(b.place, view, 4); break;
        case 24: if (packPhase) packJitter(lookNumbers + 2); vec(b.place, lookNumbers, 4); break;
        case 100: mat(b.place, topOf(2 + b.i)); break;
        case 101: vec(b.place, O.env[b.i].color, 4); break;
        case 102: vec(b.place, O.gen[b.i / 10].object[b.i % 10], 4); break;
        case 103: vec(b.place, O.gen[b.i / 10].eye[b.i % 10], 4); break;
        case 104: vec(b.place, O.light[b.i & 7].ambient, 4); break;
        case 105: vec(b.place, O.light[b.i & 7].diffuse, 4); break;
        case 106: vec(b.place, O.light[b.i & 7].position, 4); break;
        case 107: vec(b.place, O.light[b.i & 7].fade, 4); break;
    }
}

// ---- drawing

// Everything that prepare() should take instead of what is bound; put back at the end
struct Instead {
    float constant[ATTRIBUTES][4];
    // count 0: the corners are not in the order of the numbers
    Instead(Vao *m, GLenum mode, int count, bool line, bool point) {
        drawVao = m;
        if (!S.prog && pack) drawProg = packChoose(m, mode, count, line, point);
        if (packSkip) return;
        if (!S.prog && !drawProg) drawProg = fixedFor(m, line, point);
        Prog *p = drawProg ?: find(progs, S.prog);
        if (p && p->linked) {
            giveNumbers(p);
            memcpy(constant, S.constant, sizeof constant);
            for (auto &in : p->g.inputs) if (in.location < ATTRIBUTES && !in.name.rfind("cm_", 0)) memcpy(constant[in.location], O.now[in.location], 16);
            if (p->pack) packConstants(constant), packGive(p);
            drawConstant = constant;
        }
    }
    ~Instead() { drawProg = nullptr, drawVao = nullptr, drawConstant = nullptr, packSkip = false; }
};

// Metal's lines are one pixel wide. Wider ones become rectangles, the shader turns them to the viewer
static const Attribute &pick(const Vao *v, int i) { return v->a[i].on ? v->a[i] : v->c[i]; }
static bool wideLines(GLenum mode, const Vao *v, int64_t first, int count) {
    if (S.prog || O.lineWidth < 1.5f || shapeOf(mode) != 1) return false;
    struct Point { float p[3], line[4], t[2]; uint8_t c[4]; };
    static std::vector<Point> &points = *new std::vector<Point>;
    points.clear();
    const Attribute &p = pick(v, AT_VERTEX), &c = pick(v, AT_COLOR), &t = pick(v, AT_TEX);
    if (!p.on) return true;
    auto at = [&](int64_t i) {
        Point q;
        float f[4];
        fetch(p, first + i, f), memcpy(q.p, f, 12);
        if (c.on) fetch(c, first + i, f);
        else memcpy(f, O.now[AT_COLOR], 16);
        for (int k = 0; k < 4; k++) q.c[k] = byteOf(f[k]);
        if (t.on) fetch(t, first + i, f);
        else memcpy(f, O.now[AT_TEX], 16);
        memcpy(q.t, f, 8);
        return q;
    };
    int lines = mode == GL_LINES ? count / 2 : mode == GL_LINE_LOOP ? count : count - 1;
    for (int i = 0; i < lines; i++) {
        Point a = at(mode == GL_LINES ? i * 2 : i), b = at(mode == GL_LINES ? i * 2 + 1 : (i + 1) % count);
        float d[3] = {b.p[0] - a.p[0], b.p[1] - a.p[1], b.p[2] - a.p[2]}, l = sqrtf(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
        if (l == 0) continue;
        for (int k = 0; k < 3; k++) a.line[k] = b.line[k] = d[k] / l;
        a.line[3] = -1, points.push_back(a), a.line[3] = 1, points.push_back(a);
        b.line[3] = 1, points.push_back(b), b.line[3] = -1, points.push_back(b);
    }
    if (points.empty()) return true;
    static Vao &from = *new Vao, &m = *new Vao;
    auto set = [&](int i, int size, GLenum type, bool norm, const void *where) {
        Attribute &a = from.c[i];
        a.on = true, a.size = size, a.type = type, a.norm = norm, a.stride = sizeof(Point), a.off = (uint64_t)where;
    };
    set(AT_VERTEX, 3, GL_FLOAT, false, points[0].p);
    set(AT_LINE, 4, GL_FLOAT, false, points[0].line);
    set(AT_COLOR, 4, GL_UNSIGNED_BYTE, true, points[0].c);
    set(AT_TEX, 2, GL_FLOAT, false, points[0].t);
    if (!gather(&from, 0, points.size(), m)) return true;
    bool cull = S.cull, offset = S.offsetFill;
    GLenum fill = S.fill;
    S.cull = S.offsetFill = false, S.fill = GL_FILL;
    {
        Instead now(&m, QUADS, 0, true, false);
        arrays(QUADS, 0, (GLsizei)points.size(), 1);
    }
    S.cull = cull, S.offsetFill = offset, S.fill = fill;
    return true;
}

static void recordDraw(GLenum mode, const Vao *v, int64_t count, const std::function<int64_t(int64_t)> &at);

// ---- picking: glRenderMode(GL_SELECT). Nothing is drawn, what lies in view is noted with the names that are on the stack.
// Minecraft before Alpha finds the block that one looks at this way.

static bool selecting;
static struct Pick {
    GLuint *into = nullptr;
    int size = 0, used = 0, hits = 0;
    bool overflow = false, hit = false;
    float low = 1, high = 0;  // how near and how far what the names were drawn with lies
    std::vector<GLuint> names;
} &choice = *new Pick;

// The names are about to change: what was hit under the ones of now goes into the game's buffer
static void pickWrite() {
    if (!choice.hit) return;
    auto put = [](GLuint v) { if (choice.into && choice.used < choice.size) choice.into[choice.used++] = v; else choice.overflow = true; };
    put((GLuint)choice.names.size());
    put((GLuint)(choice.low * 4294967295.0)), put((GLuint)(choice.high * 4294967295.0));
    for (GLuint n : choice.names) put(n);
    choice.hits++, choice.hit = false, choice.low = 1, choice.high = 0;
}
API void glSelectBuffer(GLsizei size, GLuint *into) { choice.into = into, choice.size = size; }
API GLint glRenderMode(GLenum mode) {
    GLint result = 0;
    if (selecting) pickWrite(), result = choice.overflow ? -1 : choice.hits;
    selecting = mode == 0x1C02;  // GL_SELECT
    choice.used = choice.hits = 0, choice.overflow = choice.hit = false, choice.low = 1, choice.high = 0, choice.names.clear();
    return result;
}
API void glInitNames() { REC(glInitNames()) if (selecting) pickWrite(), choice.names.clear(); }
API void glPushName(GLuint n) { REC(glPushName(n)) if (selecting) pickWrite(), choice.names.push_back(n); }
API void glPopName() { REC(glPopName()) if (selecting) { pickWrite(); if (!choice.names.empty()) choice.names.pop_back(); else fail(0x504); } }
API void glLoadName(GLuint n) { REC(glLoadName(n)) if (selecting) { pickWrite(); if (!choice.names.empty()) choice.names.back() = n; else fail(0x502); } }

// One shape in the space of the screen, cut at the six sides of what is seen: is anything of it left?
static void pickShape(const float (*corner)[4], int n) {
    float a[16][4], b[16][4];
    n = std::min(n, 8);
    memcpy(a, corner, n * sizeof a[0]);
    for (int side = 0; side < 6 && n; side++) {
        int axis = side / 2, m = 0;
        float sign = side & 1 ? -1.f : 1.f;
        for (int i = 0; i < n; i++) {
            const float *p = a[i], *q = a[(i + 1) % n];
            float dp = p[3] + sign * p[axis], dq = q[3] + sign * q[axis];
            if (dp >= 0) memcpy(b[m++], p, sizeof b[0]);
            if ((dp >= 0) != (dq >= 0)) {
                float t = dp / (dp - dq);
                for (int k = 0; k < 4; k++) b[m][k] = p[k] + (q[k] - p[k]) * t;
                m++;
            }
        }
        n = m;
        memcpy(a, b, n * sizeof a[0]);
    }
    for (int i = 0; i < n; i++) {
        float z = a[i][3] > 0 ? std::max(0.f, std::min(1.f, a[i][2] / a[i][3] * 0.5f + 0.5f)) : 0;
        choice.low = std::min(choice.low, z), choice.high = std::max(choice.high, z), choice.hit = true;
    }
}

static void pickArrays(GLenum mode, const Vao *v, GLint first, GLsizei count) {
    const Attribute &at = v->a[AT_VERTEX];
    if (!at.on) return;
    int one = at.type == GL_DOUBLE ? 8 : at.type == GL_SHORT ? 2 : 4, stride = at.stride ? at.stride : at.size * one;
    const uint8_t *from = at.buf ? at.buf->p + at.off : (const uint8_t *)at.off;
    if (!from) return;
    Mat all = mul(topOf(1), topOf(0));
    auto corner = [&](int i, float out[4]) {
        const uint8_t *p = from + (size_t)(first + i) * stride;
        float in[4] = {0, 0, 0, 1};
        for (int k = 0; k < at.size && k < 4; k++)
            in[k] = at.type == GL_DOUBLE ? (float)((const double *)p)[k] : at.type == GL_SHORT ? (float)((const int16_t *)p)[k]
                  : at.type == GL_INT ? (float)((const int32_t *)p)[k] : ((const float *)p)[k];
        for (int r = 0; r < 4; r++) out[r] = all.m[r] * in[0] + all.m[4 + r] * in[1] + all.m[8 + r] * in[2] + all.m[12 + r] * in[3];
    };
    float c[4][4];
    if (mode == QUADS) for (int i = 0; i + 3 < count; i += 4) { for (int k = 0; k < 4; k++) corner(i + k, c[k]); pickShape(c, 4); }
    else if (mode == GL_TRIANGLES) for (int i = 0; i + 2 < count; i += 3) { for (int k = 0; k < 3; k++) corner(i + k, c[k]); pickShape(c, 3); }
    else if (mode == GL_TRIANGLE_STRIP || mode == QUAD_STRIP) for (int i = 0; i + 2 < count; i++) { for (int k = 0; k < 3; k++) corner(i + k, c[k]); pickShape(c, 3); }
    else if (mode == GL_TRIANGLE_FAN || mode == POLYGON) for (int i = 1; i + 1 < count; i++) { corner(0, c[0]), corner(i, c[1]), corner(i + 1, c[2]); pickShape(c, 3); }
    else for (int i = 0; i < count; i++) { corner(i, c[0]); pickShape(c, 1); }
}

static bool oldArrays(GLenum mode, GLint first, GLsizei count) {
    if (!compat || drawVao) return false;
    Vao *v = vaoNow();
    if (!v || count < 1) return true;
    if (recording) {
        recordDraw(mode, v, count, [=](int64_t i) { return first + i; });
        if (recording == COMPILE) return true;
    }
    if (selecting) { pickArrays(mode, v, first, count); return true; }
    if (wideLines(mode, v, first, count)) return true;
    static Vao &m = *new Vao;
    if (!gather(v, first, count, m)) return true;
    packSolid = pack && !hasClient(v);
    Instead now(&m, mode, count, false, mode == GL_POINTS);
    packSolid = false;
    arrays(mode, 0, count, 1);
    return true;
}

static bool oldElements(GLenum mode, GLsizei count, GLenum type, uint64_t off, GLint base) {
    if (!compat || drawVao) return false;
    Vao *v = vaoNow();
    if (!v || count < 1) return true;
    if (selecting && !recording) return true;
    Buf *b = v->index;
    static Vao &m = *new Vao;
    if (!recording && b && !hasClient(v)) {
        if (!gather(v, 0, 1, m)) return true;
        Instead now(&m, mode, 0, false, mode == GL_POINTS);
        elements(mode, count, type, off, 1, base);
        return true;
    }
    const uint8_t *p = b ? b->p + off : (const uint8_t *)off;
    if (!p) return true;
    if (recording) {
        recordDraw(mode, v, count, [=](int64_t i) { return (int64_t)indexAt(p, type, (int)i) + base; });
        if (recording == COMPILE) return true;
    }
    uint32_t low = ~0u, high = 0;
    for (int i = 0; i < count; i++) { uint32_t x = indexAt(p, type, i); low = std::min(low, x), high = std::max(high, x); }
    if (high - low > 50000000u || !gather(v, (int64_t)low + base, (int64_t)high - low + 1, m)) return true;
    int n = count;
    Room r;
    if (unknownToMetal(mode)) r = listed(mode, count, n, [&](int i) { return indexAt(p, type, i) - low; });
    else {
        r = room(count * 4, 16);
        for (int i = 0; i < count; i++) ((uint32_t *)r.p)[i] = indexAt(p, type, i) - low;
    }
    Instead now(&m, mode, 0, false, mode == GL_POINTS);
    if (n && prepare(shapeOf(mode)) && vertices(0)) [enc drawIndexedPrimitives:primitive(mode) indexCount:n indexType:MTLIndexTypeUInt32 indexBuffer:r.b indexBufferOffset:r.off];
    return true;
}
API void glArrayElement(GLint) {}

// ---- lists

struct List {
    std::vector<std::function<void()>> steps;
    std::vector<Vao *> vaos;
    std::vector<Buf *> bufs;
    ~List() {
        for (Vao *v : vaos) delete v;
        for (Buf *b : bufs) { packForget(b); if (b->b) drop(b->b, b->cap); delete b; }
    }
};
static std::unordered_map<GLuint, List *> &lists = *new std::unordered_map<GLuint, List *>;
static List *listNow;
static GLuint listName, listBase;
static float nowBefore[ATTRIBUTES][4];

// Draws of the same kind without anything in between become one
static struct Batch { GLenum mode = 0; int stride = 0, count = 0; Attribute a[ATTRIBUTES]; std::vector<uint8_t> bytes; } &batch = *new Batch;
// Alpha and Beta make two triangles of every square: corners 0 1 2 0 2 3. Back to squares, which pack.inc understands
static void squaresAgain() {
    if (batch.mode != GL_TRIANGLES || batch.count % 6) return;
    size_t s = batch.stride;
    for (int i = 0; i < batch.count; i += 6) {
        const uint8_t *p = &batch.bytes[i * s];
        // The game forgets the normals of the two corners it adds: they hold anything
        for (int k = 0; k < ATTRIBUTES; k++) if (const Attribute &a = batch.a[k]; a.on && k != AT_NORMAL) {
            int n = bytesOf(a);
            if (memcmp(p + a.off, p + 3 * s + a.off, n) || memcmp(p + 2 * s + a.off, p + 4 * s + a.off, n)) return;
        }
    }
    for (int i = 0; i < batch.count / 6; i++) {
        memmove(&batch.bytes[i * 4 * s], &batch.bytes[i * 6 * s], 3 * s);
        memmove(&batch.bytes[(i * 4 + 3) * s], &batch.bytes[(i * 6 + 5) * s], s);
    }
    batch.mode = QUADS, batch.count = batch.count / 6 * 4;
    batch.bytes.resize(batch.count * s);
}
static void endBatch() {
    if (!batch.count) return;
    if (pack) squaresAgain();
    Buf *b = new Buf;
    newRoom(b, batch.bytes.size());
    memcpy(b->p, batch.bytes.data(), batch.bytes.size());
    Vao *v = new Vao;
    for (int i = 0; i < ATTRIBUTES; i++) if (batch.a[i].on) v->a[i] = batch.a[i], v->a[i].buf = b;
    listNow->bufs.push_back(b);
    listNow->vaos.push_back(v);
    GLenum mode = batch.mode;
    int count = batch.count;
    batch.count = 0;
    batch.bytes.clear();
    listNow->steps.push_back([=] {
        if (wideLines(mode, v, 0, count)) return;
        packSolid = true;
        Instead now(v, mode, count, false, mode == GL_POINTS);
        packSolid = false;
        arrays(mode, 0, count, 1);
    });
}
static void record(std::function<void()> f) { endBatch(); listNow->steps.push_back(std::move(f)); }
static void recordDraw(GLenum mode, const Vao *v, int64_t count, const std::function<int64_t(int64_t)> &at) {
    Attribute a[ATTRIBUTES];
    int stride = 0;
    bool same = batch.count && batch.mode == mode && (mode == QUADS || mode == GL_TRIANGLES || mode == GL_LINES || mode == GL_POINTS);
    const Attribute *from[ATTRIBUTES];
    for (int i = 0; i < ATTRIBUTES; i++) {
        from[i] = v->a[i].on ? &v->a[i] : &v->c[i];
        if (from[i]->on && memoryOf(*from[i])) {
            a[i] = *from[i];
            a[i].off = stride, a[i].buf = nullptr;
            if (a[i].type == GL_DOUBLE) a[i].type = GL_FLOAT;
            stride += (bytesOf(a[i]) + 3) & ~3;
        }
        same = same && a[i].on == batch.a[i].on && (!a[i].on || (a[i].type == batch.a[i].type && a[i].size == batch.a[i].size && a[i].norm == batch.a[i].norm));
    }
    if (!stride) return;
    if (!same) {
        endBatch();
        batch.mode = mode, batch.stride = stride;
        for (int i = 0; i < ATTRIBUTES; i++) a[i].stride = stride, batch.a[i] = a[i];
    }
    size_t start = batch.bytes.size();
    batch.bytes.resize(start + (size_t)count * stride);
    for (int i = 0; i < ATTRIBUTES; i++) if (a[i].on) {
        uint8_t *o = batch.bytes.data() + start + a[i].off;
        const uint8_t *p = memoryOf(*from[i]);
        int n = bytesOf(a[i]);
        for (int64_t k = 0; k < count; k++, o += stride) {
            if (from[i]->type == GL_DOUBLE) { float f[4]; fetch(*from[i], at(k), f); memcpy(o, f, n); }
            else memcpy(o, p + at(k) * from[i]->stride, n);
        }
    }
    batch.count += (int)count;
}

API GLuint glGenLists(GLsizei n) {
    if (n < 1) return 0;
    GLuint first = 1;
    static GLuint next = 1;
    first = next, next += n;
    for (int i = 0; i < n; i++) lists[first + i] = new List;
    return first;
}
API void glNewList(GLuint n, GLenum mode) {
    if (recording || !n) return fail(GL_INVALID_OPERATION);
    listNow = new List;
    listName = n;
    given = 0, listTex = nullptr;
    batch.count = 0, batch.bytes.clear();
    memcpy(nowBefore, O.now, sizeof nowBefore);
    recording = mode;
}
API void glEndList() {
    if (!recording) return fail(GL_INVALID_OPERATION);
    endBatch();
    if (recording == COMPILE) memcpy(O.now, nowBefore, sizeof nowBefore), O.serial++;
    recording = 0;
    List *&l = lists[listName];
    delete l;
    l = listNow;
    listNow = nullptr;
}
API void glCallList(GLuint n) {
    REC(glCallList(n))
    List *l = find(lists, n);
    if (!l) return;
    static int deep;
    if (deep > 60) return;
    GLenum r = recording;
    recording = 0, deep++;
    for (auto &f : l->steps) f();
    recording = r, deep--;
}
API void glCallLists(GLsizei n, GLenum type, const void *at) {
    for (int i = 0; i < n; i++) {
        GLuint x = type == GL_UNSIGNED_BYTE || type == GL_BYTE ? ((const uint8_t *)at)[i] : type == GL_UNSIGNED_SHORT || type == GL_SHORT ? ((const uint16_t *)at)[i] : ((const uint32_t *)at)[i];
        glCallList(listBase + x);
    }
}
API void glListBase(GLuint b) { REC(glListBase(b)) listBase = b; }
API GLboolean glIsList(GLuint n) { return n && find(lists, n); }
API void glDeleteLists(GLuint n, GLsizei count) {
    for (int i = 0; i < count; i++) if (List *l = find(lists, n + i)) lists.erase(n + i), delete l;
}

// ---- put aside and brought back

struct Aside { GLbitfield bits; State s; Old o; };
static std::vector<Aside *> &asides = *new std::vector<Aside *>;
API void glPushAttrib(GLbitfield bits) {
    REC(glPushAttrib(bits))
    if (asides.size() > 60) return fail(0x503);
    asides.push_back(new Aside{bits, S, O});
}
API void glPopAttrib() {
    REC(glPopAttrib())
    if (asides.empty()) return fail(0x504);
    Aside *a = asides.back();
    asides.pop_back();
    const State &s = a->s;
    const Old &o = a->o;
    GLbitfield b = a->bits;
    #define BACK(x) memcpy((void *)&S.x, (const void *)&s.x, sizeof S.x)
    #define BACKO(x) memcpy((void *)&O.x, (const void *)&o.x, sizeof O.x)
    if (b & 0x1) BACKO(now);
    if (b & 0x4) BACKO(lineWidth);
    if (b & 0x8) BACK(cull), BACK(cullFace), BACK(front), BACK(fill), BACK(offsetFill), BACK(biasSlope), BACK(biasUnits);
    if (b & 0x40) BACKO(lighting), BACKO(lightOn), BACKO(light), BACKO(colorMaterial), BACKO(materialMode), BACKO(sceneAmbient), BACKO(matAmbient), BACKO(matDiffuse), BACKO(matEmission), BACKO(shade);
    if (b & 0x80) BACKO(fogOn), BACKO(fogMode), BACKO(fogColor), BACKO(fogDensity), BACKO(fogStart), BACKO(fogEnd), BACKO(fogDistance);
    if (b & 0x100) BACK(depthTest), BACK(depthFunc), BACK(depthMask), BACK(clearDepth);
    if (b & 0x400) BACK(stencilOn), BACK(st), BACK(clearStencil);
    if (b & 0x800) BACK(viewport), BACK(near), BACK(far);
    if (b & 0x1000) BACKO(matrixMode), BACKO(normalize), BACKO(rescale);
    if (b & 0x2000) {
        BACK(blendOn), BACK(depthTest), BACK(cull), BACK(scissorOn), BACK(stencilOn), BACK(offsetFill), BACK(logicOn), BACK(clamp);
        BACKO(alphaOn), BACKO(fogOn), BACKO(lighting), BACKO(lightOn), BACKO(colorMaterial), BACKO(normalize), BACKO(rescale), BACKO(tex2d);
        for (int u = 0; u < OLD_UNITS; u++) BACKO(gen[u].on);
        S.other = s.other;
    }
    if (b & 0x4000) BACK(blendOn), BACK(bf), BACK(op), BACK(blendColor), BACK(mask), BACK(clearColor), BACK(logicOn), BACK(logic), BACKO(alphaOn), BACKO(alphaFunc), BACKO(alphaRef);
    if (b & 0x40000) {
        BACK(unit);
        for (int u = 0; u < UNITS; u++) for (auto &t : s.tex[u]) S.tex[u][t.first] = !t.second || find(texs, t.second) ? t.second : 0;
        BACKO(tex2d), BACKO(env), BACKO(gen);
    }
    if (b & 0x80000) BACK(scissorOn), BACK(scissor);
    #undef BACK
    #undef BACKO
    O.serial++;
    delete a;
}
struct ClientAside { GLbitfield bits; Attribute c[ATTRIBUTES]; int client; GLuint array; int pixels[10]; };
static std::vector<ClientAside> &clientAsides = *new std::vector<ClientAside>;
API void glPushClientAttrib(GLbitfield bits) {
    ClientAside a{bits, {}, O.client, S.array, {S.upRow, S.upSkipRows, S.upSkipPixels, S.upAlign, S.upHeight, S.upSkipImages, S.packRow, S.packSkipRows, S.packSkipPixels, S.packAlign}};
    if (Vao *v = vaoNow()) for (int i = 0; i < ATTRIBUTES; i++) a.c[i] = v->c[i];
    if (clientAsides.size() < 60) clientAsides.push_back(a);
}
API void glPopClientAttrib() {
    if (clientAsides.empty()) return fail(0x504);
    ClientAside a = clientAsides.back();
    clientAsides.pop_back();
    if (a.bits & 2) {
        O.client = a.client, S.array = a.array;
        if (Vao *v = vaoNow()) for (int i = 0; i < ATTRIBUTES; i++) v->c[i] = a.c[i];
    }
    if (a.bits & 1) S.upRow = a.pixels[0], S.upSkipRows = a.pixels[1], S.upSkipPixels = a.pixels[2], S.upAlign = a.pixels[3], S.upHeight = a.pixels[4], S.upSkipImages = a.pixels[5],
        S.packRow = a.pixels[6], S.packSkipRows = a.pixels[7], S.packSkipPixels = a.pixels[8], S.packAlign = a.pixels[9];
}

// ---- questions

static int oldNumbers(GLenum what, double *o) {
    auto one = [&](double v) { o[0] = v; return 1; };
    auto four = [&](const float *v, int n) { for (int i = 0; i < n; i++) o[i] = v[i]; return n; };
    int u = std::min(S.unit, OLD_UNITS - 1);
    switch (what) {
        case 0xBA6: return four(topOf(0).m, 16);
        case 0xBA7: return four(topOf(1).m, 16);
        case 0xBA8: return four(topOf(2 + u).m, 16);
        case 0x84E3: return four(turned(topOf(0)).m, 16);
        case 0x84E4: return four(turned(topOf(1)).m, 16);
        case 0x84E5: return four(turned(topOf(2 + u)).m, 16);
        case 0xBA0: return one(O.matrixMode);
        case 0xBA3: topOf(0); return one((double)O.stack[0].size());
        case 0xBA4: topOf(1); return one((double)O.stack[1].size());
        case 0xBA5: topOf(2 + u); return one((double)O.stack[2 + u].size());
        case 0xD36: case 0xD38: case 0xD39: return one(128);
        case 0xD35: case 0xD3B: return one(60);
        case 0xBB0: return one((double)asides.size());
        case 0xB00: return four(O.now[AT_COLOR], 4);
        case 0xB02: return four(O.now[AT_NORMAL], 3);
        case 0xB03: return four(O.now[AT_TEX + u], 4);
        case 0xBC1: return one(O.alphaFunc);
        case 0xBC2: return one(O.alphaRef);
        case 0xB62: return one(O.fogDensity);
        case 0xB63: return one(O.fogStart);
        case 0xB64: return one(O.fogEnd);
        case 0xB65: return one(O.fogMode);
        case 0xB66: return four(O.fogColor, 4);
        case 0xB53: return four(O.sceneAmbient, 4);
        case 0xB54: return one(O.shade);
        case 0xB56: return one(O.materialMode);
        case 0x84E1: return one(GL_TEXTURE0 + O.client);
        case 0x84E2: case 0x8871: return one(OLD_UNITS);
        case 0xD31: return one(LIGHTS);
        case 0xD32: return one(6);
        case 0xD52: case 0xD53: case 0xD54: case 0xD55: case 0xD57: return one(8);
        case 0xD56: return one(24);
        case 0xB33: return one(listNow ? listName : 0);
        case GL_LINE_WIDTH: return one(O.lineWidth);
        case GL_POINT_SIZE: return one(O.pointSize);
        case GL_CONTEXT_PROFILE_MASK: return one(GL_CONTEXT_COMPATIBILITY_PROFILE_BIT);
        case GL_CONTEXT_FLAGS: return one(0);
        case 0x8074: case 0x8075: case 0x8076: case 0x8078: { Vao *v = vaoNow(); return one(v && v->c[placeOf(what)].on); }
        default: return 0;
    }
}
API void glGetLightfv(GLenum l, GLenum what, GLfloat *o) {
    int i = l - 0x4000;
    if (i < 0 || i >= LIGHTS) return;
    memcpy(o, what == 0x1200 ? O.light[i].ambient : what == 0x1201 ? O.light[i].diffuse : O.light[i].position, countOf(what) * 4);
}
API void glGetMaterialfv(GLenum, GLenum what, GLfloat *o) { memcpy(o, what == 0x1200 ? O.matAmbient : what == 0x1201 ? O.matDiffuse : O.matEmission, countOf(what) * 4); }
API void glGetTexEnvfv(GLenum, GLenum what, GLfloat *o) { const TexEnv &e = O.env[std::min(S.unit, OLD_UNITS - 1)]; if (what == 0x2201) memcpy(o, e.color, 16); else *o = e.mode; }
API void glGetTexEnviv(GLenum, GLenum what, GLint *o) { const TexEnv &e = O.env[std::min(S.unit, OLD_UNITS - 1)]; if (what == 0x2201) for (int i = 0; i < 4; i++) o[i] = (GLint)(e.color[i] * 2147483647.0); else *o = e.mode; }

static void oldStart() {
    zeroVao = new Vao;
    for (auto &a : O.now) a[0] = a[1] = a[2] = 0, a[3] = 1;
    for (float &f : O.now[AT_COLOR]) f = 1;
    O.now[AT_NORMAL][2] = 1;
    for (int i = 0; i < 4; i++) O.light[0].diffuse[i] = 1;
}

// ---- the older names of shaders and programs, both called "objects" (GL_ARB_shader_objects)

API GLuint glCreateShaderObjectARB(GLenum type) { return glCreateShader(type); }
API GLuint glCreateProgramObjectARB(void) { return glCreateProgram(); }
API void glDeleteObjectARB(GLuint n) { if (glIsProgram(n)) glDeleteProgram(n); else glDeleteShader(n); }
API void glAttachObjectARB(GLuint n, GLuint shader) { glAttachShader(n, shader); }
API void glDetachObjectARB(GLuint n, GLuint shader) { glDetachShader(n, shader); }
API void glUseProgramObjectARB(GLuint n) { glUseProgram(n); }
API GLuint glGetHandleARB(GLenum what) { return what == 0x8B40 ? S.prog : 0; }
API void glGetInfoLogARB(GLuint n, GLsizei max, GLsizei *length, GLchar *out) { if (glIsProgram(n)) glGetProgramInfoLog(n, max, length, out); else glGetShaderInfoLog(n, max, length, out); }
API void glGetObjectParameterivARB(GLuint n, GLenum what, GLint *out) {
    bool program = glIsProgram(n);
    if (what == 0x8B4E) *out = program ? 0x8B40 : 0x8B48;
    else if (program) glGetProgramiv(n, what, out);
    else glGetShaderiv(n, what == 0x8B4F ? GL_SHADER_TYPE : what, out);
}
API void glGetObjectParameterfvARB(GLuint n, GLenum what, GLfloat *out) { GLint v = 0; glGetObjectParameterivARB(n, what, &v); *out = (GLfloat)v; }
void glGetAttachedShaders(GLuint n, GLsizei max, GLsizei *length, GLuint *out) {
    Prog *p = find(progs, n);
    int i = 0;
    for (auto &s : shaders) if (p && i < max && std::find(p->shaders.begin(), p->shaders.end(), s.second) != p->shaders.end()) out[i++] = s.first;
    if (length) *length = i;
}
API void glGetAttachedObjectsARB(GLuint n, GLsizei max, GLsizei *length, GLuint *out) { glGetAttachedShaders(n, max, length, out); }
API void glClientActiveTextureARB(GLenum t) { glClientActiveTexture(t); }
API void glMultiTexCoord2fARB(GLenum t, GLfloat x, GLfloat y) { glMultiTexCoord2f(t, x, y); }
API void glMultiTexCoord4fARB(GLenum t, GLfloat x, GLfloat y, GLfloat z, GLfloat w) { glMultiTexCoord4f(t, x, y, z, w); }
API void glSecondaryColor3fEXT(GLfloat r, GLfloat g, GLfloat b) { glSecondaryColor3f(r, g, b); }
API void glSecondaryColorPointerEXT(GLint n, GLenum type, GLsizei stride, const void *p) { glSecondaryColorPointer(n, type, stride, p); }
API void glFogCoordfEXT(GLfloat f) { glFogCoordf(f); }
API void glFogCoordPointerEXT(GLenum type, GLsizei stride, const void *p) { glFogCoordPointer(type, stride, p); }
