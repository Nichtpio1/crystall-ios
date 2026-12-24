// Copyright (C) 2026 Nichtpino1. GPL-3.0-or-later, see LICENSE in the repository.
// Only for the test build: the Metal engine without Metal. It translates every shader like the real one and follows the
// commands, but draws nothing. So any computer can tell whether the game runs, all shaders translate and nothing is unbound.
#include "../../../crystall-metal/native/translate.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <jni.h>
#include <map>
#include <mutex>
#include <set>

#define JFN(ret, name) extern "C" JNIEXPORT ret JNICALL Java_net_crystall_metal_CM_##name

enum Op {
    OP_BEGIN = 1, OP_END, OP_PIPELINE, OP_UNIFORM, OP_TEXTURE, OP_SCISSOR, OP_VB, OP_IB, OP_DRAWI, OP_DRAW, OP_CLEAR,
    OP_WRITE_BUF, OP_COPY_BUF, OP_WRITE_TEX, OP_TEX_TO_BUF, OP_TEX_TO_TEX, OP_PRESENT, OP_DELETE, OP_COMMIT, OP_BEGIN_MULTI,
    OP_MIPS, OP_CLEAR_FLOAT, OP_BEGIN_PASS, OP_VERTICES_AT, OP_DRAWI_FULL, OP_DRAW_FULL, OP_DRAWI_INDIRECT, OP_DRAW_INDIRECT, OP_PUSH,
    OP_CLEAR_AREA, OP_VIEWPORT, OP_DISPATCH
};
struct Buf { int64_t size; uint8_t *p; };
struct Pipe {
    std::string label;
    bool ok = false;
    std::vector<int> buffers, textures;
    int64_t draws = 0;
};
static const size_t BLOCK = 256 << 10;
static std::map<std::string, int> ids;
static std::vector<std::string> names;
static std::vector<Pipe *> pipes;
static std::set<std::string> said;
static std::mutex lock;
static int64_t done, passes;

static void say(const std::string &s) {
    if (said.insert(s).second) {
        fprintf(stderr, "[Dry] %s\n", s.c_str());
        fflush(stderr);
    }
}
static int id(const std::string &s) {
    auto i = ids.find(s);
    if (i != ids.end()) return i->second;
    names.push_back(s);
    return ids[s] = (int)names.size() - 1;
}
static std::string str(JNIEnv *e, jstring s) {
    if (!s) return "";
    const char *c = e->GetStringUTFChars(s, nullptr);
    std::string r = c;
    e->ReleaseStringUTFChars(s, c);
    return r;
}
static std::vector<std::string> strings(JNIEnv *e, jobjectArray a) {
    std::vector<std::string> r;
    for (int i = 0; i < e->GetArrayLength(a); i++) {
        jstring s = (jstring)e->GetObjectArrayElement(a, i);
        r.push_back(str(e, s));
        e->DeleteLocalRef(s);
    }
    return r;
}
static std::vector<jint> ints(JNIEnv *e, jintArray a) {
    std::vector<jint> r(e->GetArrayLength(a));
    e->GetIntArrayRegion(a, 0, (jsize)r.size(), r.data());
    return r;
}
static std::vector<uint32_t> words(JNIEnv *e, jbyteArray a) {
    std::vector<uint32_t> r(a ? e->GetArrayLength(a) / 4 : 0);
    if (a) e->GetByteArrayRegion(a, 0, (jsize)r.size() * 4, (jbyte *)r.data());
    return r;
}

static jlong make(const std::string &label, const std::string &vs, const std::string &fs, const std::vector<cm::Attribute> &attrs, cm::Options &opt) {
    Pipe *p = new Pipe();
    p->label = label;
    cm::Program prog;
    std::string error;
    p->ok = cm::translate(vs, fs, attrs, opt, prog, error);
    std::lock_guard<std::mutex> g(lock);
    if (!p->ok) say("DOES NOT TRANSLATE " + label + ": " + error.substr(0, 1500));
    for (cm::Shader *s : {&prog.vertex, &prog.fragment}) {
        for (auto &b : s->buffers) p->buffers.push_back(id(b));
        for (auto &t : s->textures) p->textures.push_back(id(t.name));
        // What Metal does not take
        if (s->buffers.size() > 24) say("TOO MANY BUFFERS " + label);
        int samplers = 0;
        for (auto &t : s->textures) samplers = std::max(samplers, t.sampler + 1);
        if (samplers > 16 || s->textures.size() > 31) say("TOO MANY TEXTURES " + label + " " + std::to_string(s->textures.size()));
    }
    for (auto &in : prog.inputs) {
        if (in.attribute < 0) say("vertex data that is not there: " + label);
    }
    if (const char *f = getenv("DRY_SHADERS")) {
        std::string n = label;
        for (char &c : n) if (!isalnum((unsigned char)c)) c = '_';
        for (int k = 0; k < 2; k++) {
            FILE *o = fopen((std::string(f) + "/" + n + (k ? ".frag" : ".vert") + ".metal").c_str(), "w");
            if (o) {
                fputs((k ? prog.fragment : prog.vertex).msl.c_str(), o);
                fclose(o);
            }
        }
    }
    pipes.push_back(p);
    return (jlong)p;
}

struct Reader {
    const uint8_t *p;
    int32_t i() { int32_t v; memcpy(&v, p, 4); p += 4; return v; }
    int64_t l() { int64_t v; memcpy(&v, p, 8); p += 8; return v; }
};

static Pipe *pipe_;
static Buf *indices, *vertices;
static int wide;
static bool open_;
static std::map<int, Buf *> uniforms;
static std::set<int> textures;

static void begin() {
    pipe_ = nullptr;
    indices = vertices = nullptr;
    uniforms.clear();
    textures.clear();
    open_ = true;
    passes++;
}
static void draw(bool indexed, int64_t first, int64_t count) {
    if (!pipe_) return say("DRAWN WITHOUT A PIPELINE");
    pipe_->draws++;
    if (!open_) say("DRAWN OUTSIDE A PASS: " + pipe_->label);
    if (!pipe_->ok) return;
    for (int b : pipe_->buffers) {
        if (names[b] == "CmVertices" ? !vertices : !uniforms.count(b)) say("NOT BOUND: buffer " + names[b] + " of " + pipe_->label);
    }
    for (int t : pipe_->textures) {
        if (!textures.count(t) && !uniforms.count(t)) say("NOT BOUND: texture " + names[t] + " of " + pipe_->label);
    }
    if (indexed && !indices) return say("NO INDICES: " + pipe_->label);
    if (indexed && (first + count) * (wide ? 4 : 2) > indices->size) say("INDICES PAST THE END: " + pipe_->label);
}

static void run(const uint8_t *data, size_t len) {
    Reader r = {data};
    const uint8_t *end = data + len;
    while (r.p < end) {
        int op = r.i(), a = r.i();
        switch (op) {
            case OP_BEGIN: r.p += 32; begin(); break;
            case OP_BEGIN_MULTI: r.p += 8 + (a & 255) * 8; begin(); break;
            case OP_BEGIN_PASS: {
                r.l();
                r.i();
                bool keep = r.i();
                if (!keep) begin();
                open_ = true;
                r.p += 24 + a * 32;
                break;
            }
            case OP_MIPS: case OP_PRESENT: r.l(); break;
            case OP_CLEAR_FLOAT: r.p += 24; break;
            case OP_END: open_ = false; break;
            case OP_PIPELINE: pipe_ = (Pipe *)r.l(); break;
            case OP_UNIFORM: {
                Buf *b = (Buf *)r.l();
                int64_t off = r.l();
                uniforms[a] = b;
                if (b && (off < 0 || off >= b->size)) say("UNIFORM PAST THE END: " + names[a]);
                break;
            }
            case OP_TEXTURE: r.p += 16; textures.insert(a); break;
            case OP_SCISSOR: case OP_VIEWPORT: r.p += 16; break;
            case OP_VB: vertices = (Buf *)r.l(); break;
            case OP_VERTICES_AT: {
                Buf *b = (Buf *)r.l();
                r.l();
                if (a == 0) vertices = b;
                break;
            }
            case OP_IB: indices = (Buf *)r.l(); wide = a; break;
            case OP_DRAWI_FULL: {
                int first = r.i(), count = r.i();
                r.p += 8;
                if (a > 0) draw(true, first, count);
                break;
            }
            case OP_DRAWI: {
                r.i();
                int first = r.i(), count = r.i();
                r.i();
                draw(true, first, count);
                break;
            }
            case OP_DRAW_FULL: r.p += 16; if (a > 0) draw(false, 0, 0); break;
            case OP_DRAW: r.p += 8; draw(false, 0, 0); break;
            case OP_DRAWI_INDIRECT: case OP_DRAW_INDIRECT: r.p += 16; draw(op == OP_DRAWI_INDIRECT, 0, 0); break;
            case OP_PUSH: r.p += (a + 7) & ~7; break;
            case OP_CLEAR_AREA: r.p += 56; break;
            case OP_CLEAR: r.p += 48; break;
            case OP_DISPATCH: r.p += 16; draw(false, 0, 0); break;
            case OP_WRITE_BUF: case OP_COPY_BUF: r.p += 40; break;
            case OP_WRITE_TEX: r.p += 48; break;
            case OP_TEX_TO_BUF: r.p += 40; break;
            case OP_TEX_TO_TEX: r.p += 40; break;
            case OP_DELETE: {
                void *x = (void *)r.l();
                if (a == 1 && x) {
                    free(((Buf *)x)->p);
                    ((Buf *)x)->p = nullptr;
                }
                break;
            }
            case OP_COMMIT: {
                done = r.l();
                if (done % 200 == 0) {
                    const char *f = getenv("DRY_DRAWS");
                    FILE *o = f ? fopen(f, "w") : nullptr;
                    if (o) {
                        fprintf(o, "%lld frames, %lld passes\n", (long long)done, (long long)passes);
                        for (Pipe *p : pipes) if (p->draws) fprintf(o, "%9lld %s\n", (long long)p->draws, p->label.c_str());
                        fclose(o);
                    }
                }
                break;
            }
            default: say("UNKNOWN COMMAND " + std::to_string(op)); return;
        }
    }
    if (r.p != end) say("THE COMMANDS HAVE A WRONG SIZE");
}

JFN(jstring, init)(JNIEnv *e, jclass, jlong) { return e->NewStringUTF("Dry run"); }
JFN(jint, limit)(JNIEnv *, jclass, jint what) { return what == 2 ? 1 : what == 0 ? 16384 : 16; }
JFN(jint, name)(JNIEnv *e, jclass, jstring s) { std::lock_guard<std::mutex> g(lock); return id(str(e, s)); }
JFN(jlong, newBuffer)(JNIEnv *, jclass, jlong size, jint) { return (jlong)new Buf{size, (uint8_t *)calloc(1, size + 16)}; }
JFN(jlong, contents)(JNIEnv *, jclass, jlong b) { return (jlong)((Buf *)b)->p; }
JFN(jlong, newTexture)(JNIEnv *, jclass, jint, jint, jint, jint, jint, jint, jstring) { return (jlong) new int64_t; }
JFN(jlong, newView)(JNIEnv *, jclass, jlong, jint, jint) { return (jlong) new int64_t; }
JFN(jlong, newSampler)(JNIEnv *, jclass, jboolean, jboolean, jboolean, jboolean, jint, jfloat, jboolean) { return (jlong) new int64_t; }

JFN(jlong, newCompute)(JNIEnv *e, jclass, jstring label, jstring source) {
    Pipe *p = new Pipe();
    p->label = str(e, label);
    cm::Program prog;
    cm::Options opt;
    std::string error;
    p->ok = cm::translateCompute(str(e, source), opt, prog, error);
    std::lock_guard<std::mutex> g(lock);
    if (!p->ok) say("DOES NOT TRANSLATE " + p->label + ": " + error.substr(0, 1500));
    for (auto &b : prog.vertex.buffers) p->buffers.push_back(id(b));
    for (auto &t : prog.vertex.textures) p->textures.push_back(id(t.name));
    pipes.push_back(p);
    return (jlong)p;
}
JFN(jlong, newPipeline)(JNIEnv *e, jclass, jstring label, jstring vs, jstring fs, jintArray state, jfloat, jfloat, jobjectArray an, jintArray ai,
                        jobjectArray, jintArray, jintArray, jintArray) {
    std::vector<std::string> n = strings(e, an);
    std::vector<jint> v = ints(e, ai);
    std::vector<cm::Attribute> attrs;
    for (size_t i = 0; i < n.size(); i++) attrs.push_back({n[i], v[i * 2], v[i * 2 + 1]});
    cm::Options opt;
    opt.points = ints(e, state)[0] == 0;
    return make(str(e, label), str(e, vs), str(e, fs), attrs, opt);
}

JFN(jlong, newPipelineFull)(JNIEnv *e, jclass, jstring label, jstring vs, jstring fs, jbyteArray vb, jbyteArray fb, jintArray state, jfloat, jfloat,
                            jobjectArray an, jintArray ai, jintArray, jobjectArray bindings, jintArray, jintArray, jintArray) {
    std::vector<std::string> n = strings(e, an);
    std::vector<jint> v = ints(e, ai), s = ints(e, state);
    std::vector<cm::Attribute> attrs;
    for (size_t i = 0; i < n.size(); i++) attrs.push_back({n[i], v[i * 4], v[i * 4 + 1], v[i * 4 + 2], v[i * 4 + 3]});
    cm::Options opt;
    opt.points = s[0] == 0;
    opt.zeroToOne = true;
    opt.mirrored = s.size() > 7 && s[7];
    opt.spirv[0] = words(e, vb);
    opt.spirv[1] = words(e, fb);
    opt.bindings = strings(e, bindings);
    return make(str(e, label), str(e, vs), str(e, fs), attrs, opt);
}

JFN(jboolean, pipelineOk)(JNIEnv *, jclass, jlong p) { return ((Pipe *)p)->ok; }
JFN(jint, blockSize)(JNIEnv *, jclass) { return (jint)BLOCK; }
JFN(jlong, submit)(JNIEnv *, jclass, jlong block, jint len) {
    std::lock_guard<std::mutex> g(lock);
    if (!block) return (jlong)malloc(BLOCK);
    run((uint8_t *)block, len);
    return block;
}
JFN(jlong, done)(JNIEnv *, jclass) { return done; }
JFN(jboolean, await)(JNIEnv *, jclass, jlong, jlong) { return JNI_TRUE; }
JFN(jlong, gpuTime)(JNIEnv *, jclass) { return 0; }
JFN(void, vsync)(JNIEnv *, jclass, jboolean) {}
JFN(void, copyPixels)(JNIEnv *, jclass, jlong src, jlong srcRow, jint sc, jlong dst, jlong dstRow, jint dc, jint w, jint h) {
    for (int y = 0; y < h; y++) {
        const uint8_t *s = (const uint8_t *)src + y * srcRow;
        uint8_t *d = (uint8_t *)dst + y * dstRow;
        for (int x = 0; x < w; x++, s += sc, d += dc) {
            for (int c = 0; c < dc; c++) d[c] = c < sc ? s[c] : c == 3 ? 255 : 0;
        }
    }
}
