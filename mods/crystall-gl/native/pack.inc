// ---------------------------------------------------------------- the Crystall shader for Minecraft before 1.17 (part of gl.mm)
//
// The same files as in Crystall's mod (mods/crystall-shader), which Iris runs there. Nothing like Iris exists for the
// oldest versions, so this does its work: the world is drawn into pictures of its own with the shader's programs, from
// the point of view of the sun as well, and the steps after it (sky, clouds, mirrors, glow) follow as in shaders.properties.
//
// What the game never says is worked out here: which way a block's side looks and what it is made of (from the corners and
// the picture of all blocks), where the player is (from the places of the chunks), where the sun is (from the square the
// game draws for it), rain, water over the head and the dimension.
// Switched on with CRYSTALL_GL_LOOK. When a program cannot be made, look.inc takes over.

#include "pack_text.inc"

enum { P_TERRAIN, P_WATER, P_ENTITY, P_ENTITY_LATE, P_DUST, P_PARTICLES, P_WEATHER, P_HAND, P_GLINT, P_GLINT_HAND, P_SHADOW, P_HEAVEN, P_WORLD, P_STEADY, P_BRIGHT, P_GLOW, P_LAST, P_COUNT };
static const struct { const char *file, *defines; } PACK_PROGRAMS[P_COUNT] = {
    {"solid", "TERRAIN"}, {"water", ""}, {"solid", "ENTITY"}, {"solid", "ENTITY,LATE"}, {"solid", "PARTICLES"}, {"solid", "PARTICLES,LATE"}, {"solid", "PARTICLES,RAIN,LATE"}, {"solid", "ENTITY,HAND"},
    {"plain", "GLINT,STRENGTH 0.9"}, {"plain", "GLINT,HAND,STRENGTH 0.9"},
    {"shadow", ""}, {"heaven", ""}, {"world", ""}, {"steady", ""}, {"bright", ""}, {"glow", ""}, {"last", ""}};
static const char *const PACK_WORLDS[3] = {"OVERWORLD", "NETHER", "END"};
static const int SHADOW_SIZE = 1536;       // as in lib/settings.glsl
static const float SHADOW_FAR = 96;
enum { AT_KIND = 1, AT_MIDDLE = 6 };       // mc_Entity, mc_midTexCoord: places that nothing of this time uses

// ---- the numbers of the shader

static struct Numbers {
    Mat view, viewInverse, projection, projectionInverse, viewBefore, projectionBefore, shadowView, shadowViewInverse, shadowProjection;
    float eye[3] = {0, 70, 0}, eyeBefore[3] = {0, 70, 0}, sun[3] = {0, 100, 0}, light[3] = {0, 100, 0}, fog[3] = {0, 0, 0}, sky[3] = {0.5f, 0.7f, 1}, entity[4] = {0, 0, 0, 0};
    float w = 1, h = 1, time = 0, rain = 0, wet = 0, far = 128, zero = 0, bright = 0.5f, dripping = 0, rainfall = 0, puddles = 0, middle = 1;
    int frame = 0, inWater = 0, moon = 0, clock = 0, none = 0, eyeLight[2] = {0, 240};
} &N = *new Numbers;
static uint64_t packSerial = 1;
struct PackNumber { const char *name; const void *from; glsl::Base base; int rows, cols; };
static const PackNumber PACK_NUMBERS[] = {
    {"gbufferModelView", N.view.m, glsl::FLOAT, 4, 4}, {"gbufferModelViewInverse", N.viewInverse.m, glsl::FLOAT, 4, 4}, {"gbufferProjection", N.projection.m, glsl::FLOAT, 4, 4},
    {"gbufferProjectionInverse", N.projectionInverse.m, glsl::FLOAT, 4, 4}, {"gbufferPreviousModelView", N.viewBefore.m, glsl::FLOAT, 4, 4}, {"gbufferPreviousProjection", N.projectionBefore.m, glsl::FLOAT, 4, 4},
    {"shadowModelView", N.shadowView.m, glsl::FLOAT, 4, 4}, {"shadowModelViewInverse", N.shadowViewInverse.m, glsl::FLOAT, 4, 4}, {"shadowProjection", N.shadowProjection.m, glsl::FLOAT, 4, 4},
    {"cameraPosition", N.eye, glsl::FLOAT, 3, 1}, {"previousCameraPosition", N.eyeBefore, glsl::FLOAT, 3, 1}, {"sunPosition", N.sun, glsl::FLOAT, 3, 1}, {"shadowLightPosition", N.light, glsl::FLOAT, 3, 1},
    {"fogColor", N.fog, glsl::FLOAT, 3, 1}, {"skyColor", N.sky, glsl::FLOAT, 3, 1}, {"entityColor", N.entity, glsl::FLOAT, 4, 1}, {"viewWidth", &N.w, glsl::FLOAT, 1, 1}, {"viewHeight", &N.h, glsl::FLOAT, 1, 1},
    {"frameTimeCounter", &N.time, glsl::FLOAT, 1, 1}, {"rainStrength", &N.rain, glsl::FLOAT, 1, 1}, {"wetness", &N.wet, glsl::FLOAT, 1, 1}, {"far", &N.far, glsl::FLOAT, 1, 1}, {"nightVision", &N.zero, glsl::FLOAT, 1, 1},
    {"blindness", &N.zero, glsl::FLOAT, 1, 1}, {"screenBrightness", &N.bright, glsl::FLOAT, 1, 1}, {"dripping", &N.dripping, glsl::FLOAT, 1, 1}, {"rainfall", &N.rainfall, glsl::FLOAT, 1, 1},
    {"puddles", &N.puddles, glsl::FLOAT, 1, 1}, {"centerDepthSmooth", &N.middle, glsl::FLOAT, 1, 1}, {"frameCounter", &N.frame, glsl::INT, 1, 1}, {"isEyeInWater", &N.inWater, glsl::INT, 1, 1},
    {"moonPhase", &N.moon, glsl::INT, 1, 1}, {"worldTime", &N.clock, glsl::INT, 1, 1}, {"heldBlockLightValue", &N.none, glsl::INT, 1, 1}, {"heldBlockLightValue2", &N.none, glsl::INT, 1, 1},
    {"eyeBrightnessSmooth", N.eyeLight, glsl::INT, 2, 1}};
// Texture units that no game of this time knows
enum { U_NOISE = 8, U_COLOR = 9, U_DEPTH0 = 17, U_DEPTH1 = 18, U_SHADOW = 19 };

struct PackProgram { Prog *p = nullptr; uint64_t given = 0; std::vector<std::pair<int, const PackNumber *>> numbers; };
static PackProgram packPrograms[3][P_COUNT];
static std::unordered_map<const Prog *, PackProgram *> &packOf = *new std::unordered_map<const Prog *, PackProgram *>;

static std::string packText(const std::string &name, int deep = 0) {
    std::string out;
    for (auto &f : PACK_FILES) if (name == f.name) {
        const char *p = f.text;
        while (*p) {
            const char *end = strchr(p, '\n');
            std::string line = end ? std::string(p, end) : std::string(p);
            p = end ? end + 1 : p + line.size();
            size_t a = line.find("#include \"");
            if (a == 0 && deep < 8) out += packText(line.substr(10, line.find('"', 10) - 10), deep + 1);
            else out += line + "\n";
        }
        return out;
    }
    LOG(@"the shader has no file %s", name.c_str());
    return out;
}

static Prog *packProgram(int world, int which) {
    PackProgram &q = packPrograms[world][which];
    if (q.p) return q.p->linked ? q.p : nullptr;
    std::string head[2], body = packText(std::string("/program/") + PACK_PROGRAMS[which].file + ".glsl"), d = PACK_PROGRAMS[which].defines;
    for (int s = 0; s < 2; s++) head[s] = std::string("#version 130\n#define ") + (s ? "FSH" : "VSH") + "\n#define " + PACK_WORLDS[world] + "\n";
    for (size_t at = 0; at < d.size();) {
        size_t end = std::min(d.find(',', at), d.size());
        for (auto &h : head) h += "#define " + d.substr(at, end - at) + "\n";
        at = end + 1;
    }
    Prog *p = q.p = new Prog;
    p->pack = true;
    p->vs = head[0] + body, p->fs = head[1] + body;
    p->opt.inputs = {{"mc_Entity", AT_KIND}, {"mc_midTexCoord", AT_MIDDLE}};
    if (!link(p)) { LOG(@"the shader's program %s: %s", PACK_PROGRAMS[which].file, p->log.c_str()); return nullptr; }
    for (size_t i = 0; i < p->g.uniforms.size(); i++) for (auto &n : PACK_NUMBERS) if (p->g.uniforms[i].name == n.name) q.numbers.push_back({p->firstPlace[i], &n});
    for (size_t i = 0; i < p->g.samplers.size(); i++) {
        const std::string &n = p->g.samplers[i].name;
        int color;
        p->units[i][0] = n == "tex" ? 0 : n == "noisetex" ? U_NOISE : n == "depthtex0" ? U_DEPTH0 : n == "depthtex1" ? U_DEPTH1 : n.rfind("shadowtex", 0) == 0 ? U_SHADOW
                       : sscanf(n.c_str(), "colortex%d", &color) == 1 ? U_COLOR + color : 0;
    }
    packOf[p] = &q;
    return p;
}

static void packGive(Prog *p) {
    auto it = packOf.find(p);
    if (it == packOf.end() || it->second->given == packSerial) return;
    it->second->given = packSerial;
    for (auto &n : it->second->numbers) put(p, n.first, n.second->base, n.second->rows, n.second->cols, 1, n.second->from, false);
}

// ---- what a picture of blocks looks like, square by square

static void packCells(Tex *t, int x, int y, int w, int h, const uint8_t *p, int64_t row) {
    if (t->w < 64 || t->h < 64 || t->w % 16 || t->h % 16) return;
    int cw = t->w / 16, ch = t->h / 16, red = bgr(t->f.format) ? 2 : 0;
    if ((int)t->cells.size() != cw * ch) t->cells.assign(cw * ch, {});
    for (int cy = (y + 15) / 16; cy * 16 + 16 <= y + h; cy++) for (int cx = (x + 15) / 16; cx * 16 + 16 <= x + w; cx++) {
        uint32_t c[3] = {}, a = 0, seen = 0, most = 0, least = 255;
        for (int j = 0; j < 16; j++) {
            const uint8_t *s = p + (cy * 16 + j - y) * row + (cx * 16 - x) * 4;
            for (int i = 0; i < 16; i++, s += 4) {
                most = std::max<uint32_t>(most, s[3]), least = std::min<uint32_t>(least, s[3]);
                if (s[3] < 26) continue;
                seen++, a += s[3];
                c[0] += s[red], c[1] += s[1], c[2] += s[2 - red];
            }
        }
        Cell &o = t->cells[cy * cw + cx];
        if (!seen) { o = {}; continue; }
        o.r = c[0] / seen, o.g = c[1] / seen, o.b = c[2] / seen, o.a = a / seen, o.clear = (256 - seen) * 255 / 256, o.uneven = most - least;
    }
}

// The numbers of block.properties, from the picture and the shape
static int packKind(const Cell &c, int tile, bool see, const float *n, const float *tint, float torch, float size) {
    enum { WATER = 10001, PLANT = 10002, LEAVES = 10004, GLOWS = 10005, LAVA = 10006, DIM = 10007, ICE = 10010, THICK_ICE = 10011, POLISHED = 10013, METAL = 10014, SNOW = 10015 };
    bool cross = fabsf(n[0]) > 0.4f && fabsf(n[2]) > 0.4f && fabsf(n[1]) < 0.2f;
    if (lookAtlas == 1) switch (tile) {
        case 205: case 206: case 207: case 222: case 223: return WATER;
        case 237: case 238: case 239: case 254: case 255: return LAVA;
        case 12: case 13: case 15: case 28: case 29: case 30: case 39: case 56: case 63: case 73: case 79: case 88: case 89: case 90: case 91: case 92: case 93: case 94: case 95: return PLANT;
        case 55: return cross ? PLANT : METAL;
        case 52: case 53: case 132: case 133: case 143: case 196: case 197: return LEAVES;
        case 80: case 99: case 105: case 120: case 212: case 31: case 47: return GLOWS;
        case 61: case 166: return DIM;
        case 67: return ICE;
        case 66: return SNOW;
        case 37: return POLISHED;
        case 22: case 23: case 24: case 25: case 38: case 40: case 54: case 144: return METAL;
        default: return 0;
    }
    if (lookAtlas == 2) switch (tile) {
        case 14: return WATER;
        case 30: return LAVA;
        case 12: case 13: case 15: case 28: case 29: return PLANT;
        case 22: return LEAVES;
        default: return 0;
    }
    float r = c.r / 255.f, g = c.g / 255.f, b = c.b / 255.f;
    if (see) {
        float cr = r * tint[0], cg = g * tint[1], cb = b * tint[2];
        if (c.uneven > 90 || c.a > 245) return 0;
        if (cb > cg * 1.15f && cr < cb * 0.42f) return WATER;
        return r > 0.4f && b > 0.9f && g > 0.55f && c.clear < 10 ? ICE : 0;
    }
    bool green = tint[1] > tint[0] * 1.08f && tint[1] > tint[2] * 1.15f;
    if (cross && c.clear > 60 && size > 0.7f) return PLANT;
    if (!cross && c.clear > 25 && c.clear < 160 && green) return LEAVES;
    if (c.clear < 5 && r > 0.7f && g < 0.45f && b < 0.14f) return LAVA;
    if (torch > 0.985f || (torch > 0.91f && c.clear > 200)) return GLOWS;
    if (c.clear < 5 && r > 0.90f && b > 0.95f && g > 0.93f) return SNOW;
    if (c.clear < 5 && b > 0.90f && r > 0.45f && r < 0.75f && g > 0.65f) return THICK_ICE;
    return 0;
}

// packLamp is the texture unit with torches and sky: 1, from 1.15 on 2, before Beta 1.8 none
static float packSkyLevel = 15;    // how bright the sky makes a block now, in Minecraft's 15 steps

// Before Beta 1.8 a color says how bright a place is, not from what: out of it torches and sky
static void packLevel(float bright, float *torch, float *sky) {
    float k = std::max(0.f, std::min(1.f, (bright - 0.05f) / 0.95f)), level = 15 * (1 - (1 - k) / (1 + 3 * k));
    if (level > packSkyLevel + 0.7f) *torch = level / 15, *sky = 0.6f;
    else *torch = 0, *sky = std::min(1.f, level / std::max(1.f, packSkyLevel));
}

struct Extra { int8_t normal[4]; float kind, middle[2]; uint8_t color[4], lamp[4]; };
static void packFree(Buf *b) {
    if (!b->extra) return;
    if (b->extra->b) drop(b->extra->b, b->extra->cap);
    delete b->extra;
    b->extra = nullptr;
}

// Everything about the corners of a chunk that the shader wants to know and the game does not say
static bool packExtra(Vao *m, int count, const Tex *atlas, bool see) {
    Attribute &pos = m->a[AT_VERTEX], &uv = m->a[AT_TEX], &col = m->a[AT_COLOR];
    Buf *b = pos.buf;
    if (!b || !b->p || !pos.on || !uv.on || uv.buf != b || pos.stride < 12 || b->gpuWrite > completed.load()) return false;
    int64_t first = pos.off / pos.stride;
    if (m->a[AT_KIND].on && m->a[AT_KIND].buf == b->extra && b->extraOf == b->changed) return true;
    int need = (int)first + count;
    if (first * pos.stride + count * (int64_t)pos.stride > (int64_t)b->cap + pos.stride) return false;
    int lampAt = packLamp ? AT_TEX + packLamp : 0;
    if (!b->extra || b->extraOf != b->changed || b->extraCount < need) {
        if (!b->extra) b->extra = new Buf;
        newRoom(b->extra, (uint64_t)need * sizeof(Extra));
        Extra *out = (Extra *)b->extra->p;
        auto from = [&](Attribute a) { a.off -= first * a.stride; return a; };
        Attribute p = from(pos), t = from(uv), c = col, l = lampAt ? m->a[lampAt] : Attribute();
        if (col.on) c = from(col);
        if (l.on) l = from(l);
        int cw = atlas->w / 16, ch = atlas->h / 16;
        for (int i = 0; i + 3 < need; i += 4, out += 4) {
            float v[4][4], u[4][4], tint[4][4], lamp[4][4] = {}, n[3], middle[2] = {}, most = 0;
            for (int k = 0; k < 4; k++) {
                fetch(p, i + k, v[k]), fetch(t, i + k, u[k]);
                if (c.on) fetch(c, i + k, tint[k]);
                else for (float &f : tint[k]) f = 1;
                if (l.on) fetch(l, i + k, lamp[k]);
                middle[0] += u[k][0] / 4, middle[1] += u[k][1] / 4;
                for (int j = 0; j < 3; j++) most = std::max(most, tint[k][j]);
            }
            float a[3], d[3];
            for (int k = 0; k < 3; k++) a[k] = v[2][k] - v[0][k], d[k] = v[3][k] - v[1][k];
            n[0] = a[1] * d[2] - a[2] * d[1], n[1] = a[2] * d[0] - a[0] * d[2], n[2] = a[0] * d[1] - a[1] * d[0];
            float len = sqrtf(n[0] * n[0] + n[1] * n[1] + n[2] * n[2]), size = sqrtf(a[0] * a[0] + a[1] * a[1] + a[2] * a[2]);
            for (float &f : n) f = len > 0 ? f / len : &f == n + 1;
            int cx = std::max(0, std::min(cw - 1, (int)(middle[0] * cw))), cy = std::max(0, std::min(ch - 1, (int)(middle[1] * ch)));
            Cell cell = atlas->cells.empty() ? Cell() : atlas->cells[cy * cw + cx];
            float torch = 1;
            for (auto &q : lamp) torch = std::min(torch, l.on ? q[0] / 240 : 0.f);
            int kind = packKind(cell, cy * 16 + cx, see, n, tint[0], torch, size);
            // The game darkens the sides by itself: the shader knows better
            float shade = kind == 10002 ? 1 : n[1] > 0.7f ? 1 : n[1] < -0.7f ? 0.5f : fabsf(n[2]) > 0.7f ? 0.8f : fabsf(n[0]) > 0.7f ? 0.6f : 1;
            // Grey in the picture and green here: the game has colored it, and grass is never as bright as paper
            bool grey = abs(cell.r - cell.g) < 14 && abs(cell.g - cell.b) < 14, painted = grey && tint[0][1] > tint[0][2] * 1.12f;
            for (int k = 0; k < 4; k++) {
                Extra &e = out[k];
                for (int j = 0; j < 3; j++) e.normal[j] = (int8_t)lrintf(n[j] * 127);
                e.normal[3] = 0;
                e.kind = (float)kind, e.middle[0] = middle[0], e.middle[1] = middle[1];
                float now = std::max(tint[k][0], std::max(tint[k][1], tint[k][2])), scale = 1 / shade, x = 0, y = 1;
                if (!l.on) {
                    float bright = std::min(1.f, now / shade / (painted ? 0.74f : 1));
                    packLevel(bright, &x, &y);
                    if (kind == 10005 || kind == 10006) x = 1;
                    scale = 1 / std::max(0.02f, bright * shade);
                }
                float paint[3] = {tint[k][0] * scale, tint[k][1] * scale, tint[k][2] * scale};
                // The leaves of old versions are as green as a pen. Newer ones are calmer, and light makes it stronger still
                if (kind == 10004 && paint[0] < paint[1] * 0.60f && paint[2] < paint[1] * 0.40f) {
                    static const float calm[3] = {0.62f, 0.88f, 0.30f};
                    for (int j = 0; j < 3; j++) paint[j] = paint[j] * 0.35f + calm[j] * paint[1] * 0.65f;
                }
                for (int j = 0; j < 3; j++) e.color[j] = byteOf(paint[j]);
                // Water without a color of its own gets the one newer versions give it
                if (kind == 10001 && tint[k][2] < tint[k][0] * 1.3f) e.color[0] = 63, e.color[1] = 118, e.color[2] = 228;
                e.color[3] = byteOf(tint[k][3]);
                e.lamp[0] = byteOf(x * 0.9375f + 0.03125f), e.lamp[1] = byteOf(y * 0.9375f + 0.03125f), e.lamp[2] = 0, e.lamp[3] = 255;
            }
        }
        b->extraOf = b->changed, b->extraCount = need;
    }
    auto set = [&](int at, int size, GLenum type, bool norm, size_t off) {
        Attribute &a = m->a[at];
        a.on = true, a.integer = false, a.size = size, a.type = type, a.norm = norm, a.stride = sizeof(Extra), a.divisor = 0, a.buf = b->extra, a.off = first * sizeof(Extra) + off;
    };
    if (packLamp == 2) m->a[AT_TEX + 1] = m->a[AT_TEX + 2];
    set(AT_NORMAL, 4, GL_BYTE, true, offsetof(Extra, normal));
    set(AT_KIND, 1, GL_FLOAT, false, offsetof(Extra, kind));
    set(AT_MIDDLE, 2, GL_FLOAT, false, offsetof(Extra, middle));
    set(AT_COLOR, 4, GL_UNSIGNED_BYTE, true, offsetof(Extra, color));
    if (!packLamp) set(AT_TEX + 1, 4, GL_UNSIGNED_BYTE, true, offsetof(Extra, lamp));
    m->dirty = true;
    return true;
}

// ---- what stands in the sun: the chunks seen lately, and the animals of the last picture

struct Chunk { Vao v; GLenum mode; int count; float origin[3]; uint32_t changed; int seen; };
struct Thing { Vao v; Mat place; GLenum mode; int count; GLuint tex; };
static std::unordered_map<Buf *, Chunk *> &packChunks = *new std::unordered_map<Buf *, Chunk *>;
static std::vector<Thing> &packThings = *new std::vector<Thing>;
static std::vector<Buf *> &packLoose = *new std::vector<Buf *>;
static size_t packLooseUsed;
static int packPicture;

static void packForget(Buf *b) {
    auto it = packChunks.find(b);
    if (it != packChunks.end()) delete it->second, packChunks.erase(it);
    if (b->thing) for (size_t i = packThings.size(); i--;) {
        bool uses = false;
        for (auto &a : packThings[i].v.a) uses |= a.on && a.buf == b;
        if (uses) packThings.erase(packThings.begin() + i);
    }
    packFree(b);
}

// ---- pictures

static GLuint packFromName, packTexs[14], packFbos[10];
enum { T_NOISE, T_WORLD, T_LATE, T_OLD0, T_OLD1, T_SMALL, T_CLOUDS, T_SCENERY, T_CORNERS, T_SHINE, T_GLOW, T_DEPTH, T_DEPTH1, T_SHADOW };
enum { F_WORLD, F_LATE, F_HEAVEN, F_AIR, F_OLD0, F_OLD1, F_SMALL, F_GLOW, F_SHADOW };
static int packW, packH, packWorld, packSunSeen = -1000, packEndSeen = -1000;
static bool packDone, packEver, packSnow;
static float packSunView[3], packSunWorld[3] = {0.3f, 0.95f, 0}, packAskedRain;
static double packClock;
static GLuint packAtlas;
static std::unordered_map<GLuint, int> &packCounts = *new std::unordered_map<GLuint, int>;

static void packBind(int unit, GLuint name) { S.tex[unit][GL_TEXTURE_2D] = name; S.samp[unit] = 0; }

// The state of the game while the shader does its own work
struct PackKeep {
    State s = S;
    Vao *vao = drawVao;
    Prog *prog = drawProg;
    const float (*constant)[4] = drawConstant;
    bool alpha = O.alphaOn;
    GLenum rec = recording;
    PackKeep() {
        packInside = true, recording = 0;
        O.stack[0].push_back(Mat()), O.stack[1].push_back(Mat()), O.serial++;
        O.alphaOn = false;
        S.prog = 0, S.blendOn = 0, S.depthTest = S.scissorOn = S.stencilOn = S.cull = S.offsetFill = S.logicOn = S.clamp = false, S.depthMask = true, S.depthFunc = GL_LEQUAL, S.fill = GL_FILL;
        S.near = 0, S.far = 1, S.unpack = S.pack = 0, S.unit = 0;
        memset(S.mask, 15, sizeof S.mask);
        drawConstant = nullptr;
    }
    ~PackKeep() {
        S = s;
        O.stack[0].pop_back(), O.stack[1].pop_back(), O.serial++;
        O.alphaOn = alpha, recording = rec;
        drawVao = vao, drawProg = prog, drawConstant = constant;
        packInside = false;
    }
};

static void packPictureOf(int which, GLenum internal, int w, int h, GLenum min, GLenum mag, GLenum wrap = GL_CLAMP_TO_EDGE) {
    glBindTexture(GL_TEXTURE_2D, packTexs[which]);
    glTexImage2D(GL_TEXTURE_2D, 0, internal, std::max(1, w), std::max(1, h), 0, 0, 0, nullptr);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, min), glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, mag);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, wrap), glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, wrap);
}
static void packFboOf(int which, int color0, int color1, int depth) {
    S.drawFbo = packFbos[which];
    if (color0 >= 0) glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, packTexs[color0], 0);
    if (color1 >= 0) glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT1, GL_TEXTURE_2D, packTexs[color1], 0), find(fbos, S.drawFbo)->draw[1] = GL_COLOR_ATTACHMENT1;
    if (depth >= 0) glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, packTexs[depth], 0);
}

static bool packMake(int w, int h) {
    if (!packTexs[0]) {
        glGenTextures(14, packTexs), glGenFramebuffers(10, packFbos);
        NSError *e = nil;
        NSData *d = [[NSData dataWithBytesNoCopy:(void *)PACK_NOISE length:sizeof PACK_NOISE freeWhenDone:NO] decompressedDataUsingAlgorithm:NSDataCompressionAlgorithmZlib error:&e];
        if (d.length != (NSUInteger)PACK_NOISE_W * PACK_NOISE_H * 4) { LOG(@"the shader's noise: %@", e); return false; }
        packPictureOf(T_NOISE, GL_RGBA8, PACK_NOISE_W, PACK_NOISE_H, GL_LINEAR, GL_LINEAR, GL_REPEAT);
        int row = S.upRow, rows = S.upSkipRows, pixels = S.upSkipPixels;
        S.upRow = S.upSkipRows = S.upSkipPixels = 0;
        glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, PACK_NOISE_W, PACK_NOISE_H, GL_RGBA, GL_UNSIGNED_BYTE, d.bytes);
        S.upRow = row, S.upSkipRows = rows, S.upSkipPixels = pixels;
        packPictureOf(T_SHADOW, GL_DEPTH_COMPONENT32F, SHADOW_SIZE, SHADOW_SIZE, GL_LINEAR, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_COMPARE_MODE, GL_COMPARE_REF_TO_TEXTURE), glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_COMPARE_FUNC, GL_LEQUAL);
        packFboOf(F_SHADOW, -1, -1, T_SHADOW);
    }
    if (packW == w && packH == h) return true;
    packW = w, packH = h;
    const GLenum light = GL_RGBA16F;
    for (int t : {T_WORLD, T_LATE, T_OLD0, T_OLD1, T_SCENERY}) packPictureOf(t, GL_R11F_G11F_B10F, w, h, GL_LINEAR, GL_LINEAR);
    packPictureOf(T_SMALL, light, w / 4, h / 4, GL_LINEAR_MIPMAP_LINEAR, GL_LINEAR);
    packPictureOf(T_GLOW, light, w / 4, h / 4, GL_LINEAR, GL_LINEAR);
    packPictureOf(T_CLOUDS, light, w / 2, h / 2, GL_LINEAR, GL_LINEAR);
    packPictureOf(T_CORNERS, GL_R8, w / 2, h / 2, GL_LINEAR, GL_LINEAR);
    packPictureOf(T_SHINE, GL_RG8, w, h, GL_NEAREST, GL_NEAREST);
    for (int t : {T_DEPTH, T_DEPTH1}) packPictureOf(t, GL_DEPTH_COMPONENT32F, w, h, GL_NEAREST, GL_NEAREST);
    packFboOf(F_WORLD, T_WORLD, T_SHINE, T_DEPTH);
    packFboOf(F_LATE, T_LATE, -1, T_DEPTH);
    packFboOf(F_HEAVEN, T_CLOUDS, T_CORNERS, -1);
    packFboOf(F_AIR, T_LATE, T_SCENERY, -1);
    packFboOf(F_OLD0, T_OLD0, -1, -1);
    packFboOf(F_OLD1, T_OLD1, -1, -1);
    packFboOf(F_SMALL, T_SMALL, -1, -1);
    packFboOf(F_GLOW, T_GLOW, -1, -1);
    // What was before the first picture is black
    float none[4] = {0, 0, 0, 0};
    for (int f : {F_OLD0, F_OLD1}) S.drawFbo = packFbos[f], clear(GL_COLOR_BUFFER_BIT, none, 1, 0);
    return true;
}

static void packUnits() {
    packBind(U_NOISE, packTexs[T_NOISE]), packBind(U_COLOR + 2, packTexs[T_SMALL]), packBind(U_COLOR + 3, packTexs[T_CLOUDS]), packBind(U_COLOR + 4, packTexs[T_SCENERY]);
    packBind(U_COLOR + 5, packTexs[T_CORNERS]), packBind(U_COLOR + 6, packTexs[T_SHINE]), packBind(U_COLOR + 7, packTexs[T_GLOW]);
    packBind(U_DEPTH0, packTexs[T_DEPTH]), packBind(U_DEPTH1, packTexs[T_DEPTH1]), packBind(U_SHADOW, packTexs[T_SHADOW]);
}

// One step over the whole picture
static void packStep(int which, GLuint fbo, int w, int h) {
    Prog *p = packProgram(packWorld, which);
    if (!p) return;
    static Vao &quad = *new Vao;
    static Buf *corners;
    if (!corners) {
        const float v[] = {-1, -1, 0, 0, 3, -1, 2, 0, -1, 3, 0, 2};
        corners = new Buf;
        newRoom(corners, sizeof v);
        memcpy(corners->p, v, sizeof v);
        for (int at : {(int)AT_VERTEX, (int)AT_TEX}) {
            Attribute &a = quad.a[at];
            a.on = true, a.size = 2, a.type = GL_FLOAT, a.stride = 16, a.off = at == AT_VERTEX ? 0 : 8, a.buf = corners;
        }
    }
    S.drawFbo = fbo;
    S.viewport[0] = S.viewport[1] = 0, S.viewport[2] = std::max(1, w), S.viewport[3] = std::max(1, h);
    drawVao = &quad, drawProg = p;
    giveNumbers(p), packGive(p);
    arrays(GL_TRIANGLES, 0, 3, 1);
}

static bool packReady(int world) {
    // Everything at once: a new program in the middle of the game would stop it for a moment
    static int8_t good[3];
    if (good[world]) return good[world] > 0;
    double start = CFAbsoluteTimeGetCurrent();
    good[world] = 1;
    for (int i = 0; i < P_COUNT; i++) if (!(world && i == P_SHADOW) && !packProgram(world, i)) good[world] = -1;
    LOG(@"the Crystall shader (%s): %s, %.1f s", PACK_WORLDS[world], good[world] > 0 ? "ready" : "failed", CFAbsoluteTimeGetCurrent() - start);
    if (good[world] < 0) pack = false;
    return good[world] > 0;
}

// ---- the sun

static void turn3(const Mat &m, const float *v, float *o) { for (int i = 0; i < 3; i++) o[i] = m.m[i] * v[0] + m.m[4 + i] * v[1] + m.m[8 + i] * v[2]; }
static float length3(const float *v) { return sqrtf(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]); }

// Alpha and Beta draw a square as two triangles
static bool square(GLenum mode, int count) { return (mode == QUADS && count >= 4) || (mode == GL_TRIANGLES && count >= 6); }

// Before the world the game draws two squares a hundred blocks away: 60 blocks wide the sun, 40 the moon
static void packSky(const Vao *m, GLenum mode, int count) {
    if (!square(mode, count) || count > 6 || !O.tex2d[0] || S.depthMask) return;
    const Attribute &at = pick(m, AT_VERTEX), &uv = pick(m, AT_TEX), &col = pick(m, AT_COLOR);
    if (!at.on || !uv.on) return;
    float v[4][4], u[4][4], c[3] = {}, d[3];
    for (int k = 0; k < 4; k++) {
        int from = k == 3 && mode == GL_TRIANGLES ? 5 : k;
        fetch(at, from, v[k]), fetch(uv, from, u[k]);
        for (int i = 0; i < 3; i++) c[i] += v[k][i] / 4;
    }
    for (int i = 0; i < 3; i++) d[i] = v[1][i] - v[0][i];
    float away = length3(c), wide = length3(d);
    if (away < 98 || away > 102) return;
    if (wide > 58 && wide < 62) {
        turn3(topOf(0), c, packSunView);
        float a[4] = {0, 0, 0, O.now[AT_COLOR][3]};
        if (col.on) fetch(col, 0, a);
        packAskedRain = 1 - std::max(0.f, std::min(1.f, a[3]));
        packSunSeen = packPicture;
        packEver = true;
    } else if (wide > 195 && wide < 205) packEndSeen = packPicture;  // the sky of the End is a box
    else if (wide > 38 && wide < 42) {
        float u0 = 1, u1 = 0, v0 = 1;
        for (auto &q : u) u0 = std::min(u0, q[0]), u1 = std::max(u1, q[0]), v0 = std::min(v0, q[1]);
        N.moon = u1 - u0 < 0.3f ? (int)(u0 * 4 + 0.1f) + (v0 > 0.4f ? 4 : 0) : 0;
    }
}

static float smooth(float now, float to, float up, float down, float dt) { return to + (now - to) * expf(-dt * 0.6931f / std::max(0.01f, to > now ? up : down)); }

// ---- where things are

static void packOrigin(const Mat &mv, const Mat &inverseView, float *o) { turn3(inverseView, mv.m + 12, o); }

static void packShadows(GLuint atlas) {
    // The sun hardly moves: every other picture is enough
    static float eyeThen[3], lightThen[3];
    static Mat viewThen;
    static int drawn = -10;
    float light[3];
    turn3(N.viewInverse, N.light, light);
    for (float &f : light) f /= 100;
    float moved = fabsf(light[0] - lightThen[0]) + fabsf(light[1] - lightThen[1]) + fabsf(light[2] - lightThen[2]);
    bool now = packPicture - drawn > 1 || moved > 0.05f;
    if (now) {
        drawn = packPicture;
        memcpy(lightThen, light, 12), memcpy(eyeThen, N.eye, 12);
        // Seen from the light: right, up and towards it
        float up[3] = {0, 0, 1}, r[3], q[3];
        if (fabsf(light[2]) > 0.95f) up[1] = 1, up[2] = 0;
        r[0] = up[1] * light[2] - up[2] * light[1], r[1] = up[2] * light[0] - up[0] * light[2], r[2] = up[0] * light[1] - up[1] * light[0];
        float l = length3(r);
        for (float &f : r) f /= l;
        q[0] = light[1] * r[2] - light[2] * r[1], q[1] = light[2] * r[0] - light[0] * r[2], q[2] = light[0] * r[1] - light[1] * r[0];
        Mat v;
        for (int i = 0; i < 3; i++) v.m[i * 4] = r[i], v.m[i * 4 + 1] = q[i], v.m[i * 4 + 2] = light[i];
        // In steps of some blocks, or the edges of the shadows would crawl when one walks
        float step[3];
        for (int i = 0; i < 3; i++) step[i] = N.eye[i] - floorf(N.eye[i] / 4) * 4 - 2;
        turn3(v, step, v.m + 12);
        v.m[14] -= 100;
        viewThen = v;
    }
    float d[3];
    for (int i = 0; i < 3; i++) d[i] = N.eye[i] - eyeThen[i];
    N.shadowView = viewThen;
    float t[3];
    turn3(viewThen, d, t);
    for (int i = 0; i < 3; i++) N.shadowView.m[12 + i] += t[i];
    N.shadowViewInverse = inverse(N.shadowView);
    Mat p;
    p.m[0] = p.m[5] = 1 / SHADOW_FAR, p.m[10] = -2 / (256 - 0.05f), p.m[14] = -(256 + 0.05f) / (256 - 0.05f);
    N.shadowProjection = p;
    packSerial++;
    if (!now) return;

    Prog *prog = packProgram(0, P_SHADOW);
    if (!prog) return;
    S.drawFbo = packFbos[F_SHADOW];
    S.viewport[0] = S.viewport[1] = 0, S.viewport[2] = S.viewport[3] = SHADOW_SIZE;
    float none[4] = {0, 0, 0, 0};
    clear(GL_DEPTH_BUFFER_BIT, none, 1, 0);
    S.depthTest = true;
    packBind(0, atlas);
    O.stack[1].back() = p;
    auto draw = [&](Vao *v, GLenum mode, int count, const Mat &mv) {
        O.stack[0].back() = mv, O.serial++;
        drawVao = v, drawProg = prog;
        giveNumbers(prog), packGive(prog);
        arrays(mode, 0, count, 1);
    };
    for (auto it = packChunks.begin(); it != packChunks.end();) {
        Chunk &c = *it->second;
        float at[3], seen[3];
        for (int i = 0; i < 3; i++) at[i] = c.origin[i] - N.eye[i];
        float flat = std::max(fabsf(at[0] + 8), fabsf(at[2] + 8));
        if (c.changed != it->first->changed || (flat > N.far + 64 && packPicture - c.seen > 200)) { delete it->second; it = packChunks.erase(it); continue; }
        ++it;
        Mat mv = N.shadowView;
        turn3(N.shadowView, at, seen);
        for (int i = 0; i < 3; i++) mv.m[12 + i] += seen[i];
        float middle[3] = {8, 8, 8}, m[3];
        turn3(mv, middle, m);
        // Only versions with chunks of 16 blocks can be left out by their middle
        if (packEver && (fabsf(m[0] + mv.m[12]) > SHADOW_FAR + 14 || fabsf(m[1] + mv.m[13]) > SHADOW_FAR + 14)) continue;
        draw(&c.v, c.mode, c.count, mv);
    }
    for (Thing &t : packThings) {
        packBind(0, t.tex);
        Mat place = t.place;
        for (int i = 0; i < 3; i++) place.m[12 + i] -= N.eye[i];
        draw(&t.v, t.mode, t.count, mul(N.shadowView, place));
    }
}

// The first chunk of a picture: from here on the world goes into the shader's pictures
static bool packBegin(Buf *known) {
    Fbo *f = fboOf(S.drawFbo);
    Attachment color = f->color[0];
    if (!color.t || color.level || !metal(color.t)) return false;
    int w = color.t->w, h = color.t->h;
    if (S.viewport[2] < w * 9 / 10 || S.viewport[3] < h * 9 / 10) {
        static bool said;
        if (!said) said = true, LOG(@"the Crystall shader waits: the world is %d x %d in a picture of %d x %d", S.viewport[2], S.viewport[3], w, h);
        return false;
    }

    // Which dimension: the Overworld has a sun, the Nether red fog (from 1.16 on any fog, but never a sky)
    bool sun = packPicture - packSunSeen < 60, linear = O.fogOn && O.fogMode == GL_LINEAR;
    float red = O.fogColor[0], blue = std::max(O.fogColor[1], O.fogColor[2]);
    int world = sun ? 0 : packPicture - packEndSeen < 60 ? 2 : (packLamp == 2 && packEver) || (red > blue * 1.6f && red > 0.05f) ? 1 : !packEver || !linear || O.fogEnd < 80 ? 0 : 1;
    if (!packReady(world)) return false;
    packWorld = world;

    double now = CFAbsoluteTimeGetCurrent();
    float dt = packClock ? (float)std::min(1.0, now - packClock) : 0;
    packClock = now;
    N.time = fmodf(N.time + dt, 3600);
    N.w = (float)w, N.h = (float)h;
    N.viewBefore = N.view, N.projectionBefore = N.projection;
    memcpy(N.eyeBefore, N.eye, 12);
    Mat mv = topOf(0), view = mv;
    view.m[12] = view.m[13] = view.m[14] = 0;
    N.view = view, N.viewInverse = inverse(view);
    N.projection = topOf(1), N.projectionInverse = inverse(N.projection);

    // Where the eye is: a chunk stands at a multiple of 16 blocks, and nobody moves half a chunk in one picture
    float rel[3];
    packOrigin(mv, N.viewInverse, rel);
    static bool started;
    auto it = packChunks.find(known);
    for (int i = 0; i < 3; i++) {
        float origin;
        if (it != packChunks.end() && it->second->changed == known->changed) origin = it->second->origin[i];
        else if (!started) origin = i == 1 ? floorf((72 + rel[i]) / 16 + 0.5f) * 16 : 0;
        else origin = floorf((N.eye[i] + rel[i]) / 16 + 0.5f) * 16;
        N.eye[i] = origin - rel[i];
    }
    started = true;

    // The sun goes over the sky a little to the side, as in the mod
    if (sun) {
        float s[3];
        turn3(N.viewInverse, packSunView, s);
        float l = length3(s);
        for (float &v : s) v /= l > 0 ? l : 1;
        float day = std::max(0.f, std::min(1.f, s[1] * 2 + 0.5f));
        packSkyLevel = 15 - floorf((1 - day) * 11);
        const float c = 0.8192f, d = 0.5736f;
        if (fabsf(s[0]) >= fabsf(s[2])) packSunWorld[0] = s[0], packSunWorld[1] = s[1] * c, packSunWorld[2] = s[1] * d;
        else packSunWorld[2] = s[2], packSunWorld[1] = s[1] * c, packSunWorld[0] = s[1] * d;
    } else if (!packEver) packSunWorld[0] = 0.45f, packSunWorld[1] = 0.80f, packSunWorld[2] = 0.40f;
    float s[3];
    turn3(N.view, packSunWorld, s);
    bool up = packSunWorld[1] > 0;
    for (int i = 0; i < 3; i++) N.sun[i] = s[i] * 100, N.light[i] = up ? N.sun[i] : -N.sun[i];

    memcpy(N.fog, O.fogColor, 12);
    float reach = N.projection.m[14] / (N.projection.m[10] + 1);
    N.far = linear && O.fogEnd > 16 ? O.fogEnd : std::max(32.f, std::min(512.f, reach / 2));
    N.inWater = !O.fogOn || linear ? 0 : O.fogDensity >= 1 ? 2 : O.fogDensity > 0.015f && O.fogColor[2] > O.fogColor[0] * 1.8f ? 1 : 0;
    N.rain = sun ? smooth(N.rain, packAskedRain, 0.3f, 0.3f, dt) : 0;
    N.wet = smooth(N.wet, N.rain, 20, 60, dt);
    N.rainfall = packSnow ? 0 : N.rain;
    N.puddles = smooth(N.puddles, packSnow ? 0 : N.wet, 4, 6, dt);
    N.dripping = N.inWater == 1 ? 1 : smooth(N.dripping, 0, 0.05f, 0.9f, dt);
    N.frame = (N.frame + 1) % 720720;

    PackKeep keep;
    if (!packMake(w, h)) { pack = false; return false; }
    packFrom = f, packFromName = keep.s.drawFbo;
    packUnits();
    packSerial++;
    if (!packWorld) packShadows(packAtlas);
    packThings.clear(), packLooseUsed = 0;
    float none[4] = {0, 0, 0, 0};
    S.drawFbo = packFbos[F_WORLD];
    clear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT, none, 1, 0);
    packInto = find(fbos, packFbos[F_WORLD]);
    packPhase = 1;
    // These stay for the game's own draws
    for (int u = U_NOISE; u <= U_SHADOW; u++) keep.s.tex[u][GL_TEXTURE_2D] = S.tex[u][GL_TEXTURE_2D], keep.s.samp[u] = 0;
    return true;
}

// Everything solid is there: sky, dark corners, mirrors and distance. Water comes after it
static void packLate() {
    if (packPhase != 1) return;
    packPhase = 0;
    {
        PackKeep keep;
        packUnits();
        Attachment a{find(texs, packTexs[T_DEPTH]), 0, 0}, b{find(texs, packTexs[T_DEPTH1]), 0, 0};
        metal(b.t);
        copyPicture(a, b, 0, 0, packW, packH, 0, 0, packW, packH, false);
        packBind(U_COLOR, packTexs[T_WORLD]);
        packStep(P_HEAVEN, packFbos[F_HEAVEN], packW / 2, packH / 2);
        packStep(P_WORLD, packFbos[F_AIR], packW, packH);
    }
    packInto = find(fbos, packFbos[F_LATE]);
    packPhase = 2;
}

static void packFinish() {
    if (!packPhase) return;
    packLate();
    packPhase = 0, packDone = true;
    PackKeep keep;
    packUnits();
    static int turn;
    turn ^= 1;
    packBind(U_COLOR, packTexs[T_LATE]);
    packBind(U_COLOR + 1, packTexs[turn ? T_OLD0 : T_OLD1]);
    packStep(P_STEADY, packFbos[turn ? F_OLD1 : F_OLD0], packW, packH);
    packBind(U_COLOR + 1, packTexs[turn ? T_OLD1 : T_OLD0]);
    packStep(P_BRIGHT, packFbos[F_SMALL], packW / 4, packH / 4);
    glBindTexture(GL_TEXTURE_2D, packTexs[T_SMALL]);
    glGenerateMipmap(GL_TEXTURE_2D);
    packStep(P_GLOW, packFbos[F_GLOW], packW / 4, packH / 4);
    if (!packFromName || find(fbos, packFromName) == packFrom) {
        packStep(P_LAST, packFromName, packW, packH);
        float none[4] = {0, 0, 0, 0};
        clear(GL_DEPTH_BUFFER_BIT, none, 1, 0);
    }
    packFrom = packInto = nullptr;
}

// A clear of only the depth comes before the hand, and another one before the buttons. True: the shader has taken it
static bool packClear(GLbitfield bits) {
    if (!packPhase || packInside || fboOf(S.drawFbo) != packFrom || !(bits & GL_DEPTH_BUFFER_BIT)) return false;
    if (!(bits & GL_COLOR_BUFFER_BIT) && packPhase < 3) {
        packLate();
        packPhase = 3, O.serial++;
        return true;
    }
    packFinish();
    return false;
}

// Once for every picture
static void packPictureDone() {
    packFinish();
    packDone = false;
    packPicture++;
    int most = 1500;
    GLuint best = 0;
    for (auto &c : packCounts) if (c.second > most) most = c.second, best = c.first;
    if (best) packAtlas = best;
    packCounts.clear();
}

// ---- which program draws what

static bool levelQuad(const Vao *m, GLenum mode, int count, float least) {
    if (!square(mode, count)) return false;
    const Attribute &at = pick(m, AT_VERTEX);
    if (!at.on) return false;
    float a[4], b[4], c[4];
    fetch(at, 0, a), fetch(at, 1, b), fetch(at, 2, c);
    return fabsf(a[1] - b[1]) < 0.001f && fabsf(a[1] - c[1]) < 0.001f && std::max(fabsf(a[0] - c[0]), fabsf(a[2] - c[2])) >= least;
}

// An animal, for the shadow in the next picture
static void packRemember(const Vao *m, GLenum mode, int count, GLuint tex) {
    if (packWorld || count < 1 || packThings.size() > 3000) return;
    Thing t{*m, mul(N.viewInverse, topOf(0)), mode, count, tex};
    for (int i = 0; i < 3; i++) t.place.m[12 + i] += N.eye[i];
    for (int i = 0; i < ATTRIBUTES; i++) if (i != AT_VERTEX && i != AT_TEX) t.v.a[i].on = false;
    for (int i : {(int)AT_VERTEX, (int)AT_TEX}) {
        Attribute &a = t.v.a[i];
        if (!a.on || !a.buf) continue;
        if (packSolid) { a.buf->thing = true; continue; }
        // Corners that are drawn once: their memory stays until the next picture is done (see room())
        if (packLooseUsed == packLoose.size()) packLoose.push_back(new Buf);
        Buf *b = packLoose[packLooseUsed++];
        b->b = a.buf->b, b->p = a.buf->p, b->size = a.buf->size, b->cap = a.buf->cap;
        a.buf = b;
    }
    t.v.dirty = true;
    packThings.push_back(t);
}

static void packEyeLight(float sky) {
    static float now = 240;
    static double before;
    double t = CFAbsoluteTimeGetCurrent();
    now = smooth(now, std::max(0.f, std::min(1.f, sky)) * 240, 0.6f, 0.6f, (float)std::min(1.0, t - before));
    before = t;
    N.eyeLight[1] = (int)lrintf(now);
}

// The same two corners in draws that are not kept (see squaresAgain() of old.inc): they get the normal of the first one
static void packNormals(Vao *m, GLenum mode, int count) {
    Attribute &n = m->a[AT_NORMAL], &p = m->a[AT_VERTEX];
    if (packSolid || mode != GL_TRIANGLES || count < 6 || count % 6 || !n.on || !n.buf || !p.on || !p.buf || !n.buf->p) return;
    for (int i = 0; i < count; i += 6) {
        const uint8_t *v = p.buf->p + p.off + (int64_t)i * p.stride;
        uint8_t *q = n.buf->p + n.off + (int64_t)i * n.stride;
        if (memcmp(v, v + 3 * p.stride, bytesOf(p)) || memcmp(v + 2 * p.stride, v + 4 * p.stride, bytesOf(p))) return;
        memcpy(q + 3 * n.stride, q, bytesOf(n)), memcpy(q + 4 * n.stride, q, bytesOf(n));
    }
}

// What is not a block: light, and the red of an animal that was hit
static void packThing(Vao *m, int count) {
    float red[4] = {0, 0, 0, 0};
    if (packLamp == 2) {
        // From 1.15 on the second place says who was hit (3), the third one is the light
        const Attribute hit = m->a[AT_TEX + 1];
        const Attribute &c = m->a[AT_COLOR];
        if (hit.on && !packSolid && c.on && c.buf && c.buf->p && c.type == GL_UNSIGNED_BYTE && c.size == 4 && m->a[AT_NORMAL].on) for (int i = 0; i < count; i++) {
            float h[4];
            fetch(hit, i, h);
            if (h[1] > 5) continue;
            uint8_t *q = c.buf->p + c.off + (int64_t)i * c.stride;
            q[1] = (uint8_t)(q[1] * 0.5f), q[2] = (uint8_t)(q[2] * 0.5f);
        }
        m->a[AT_TEX + 1] = m->a[AT_TEX + 2];
        m->dirty = true;
    } else for (int u = 1; u < OLD_UNITS; u++) {
        // From 1.8 on the color is mixed in by the texture units
        const TexEnv &e = O.env[u];
        if (O.tex2d[u] && e.mode == 0x8570 && e.rgb == 0x8575 && e.srcRgb[0] == 0x8576) memcpy(red, e.color, 16);
    }
    if (memcmp(red, N.entity, 16)) memcpy(N.entity, red, 16), packSerial++;
}

// The program for a draw of the game, null: the built-in one of old.inc (packFixed says how it writes its colors)
static Prog *packChoose(Vao *m, GLenum mode, int count, bool line, bool point) {
    packSkip = packSame = false, packFixed = 0;
    if (!pack || packInside || recording) return nullptr;
    bool perspective = topOf(1).m[11] < -0.5f;
    if (!perspective) {
        if (packPhase && fboOf(S.drawFbo) == packFrom) packFinish();
        return nullptr;
    }
    if (packDone || (packPhase && fboOf(S.drawFbo) != packFrom)) return nullptr;
    auto bound = S.tex[0].find(GL_TEXTURE_2D);
    GLuint name = O.tex2d[0] && bound != S.tex[0].end() ? bound->second : 0;
    Tex *t = name ? find(texs, name) : nullptr;
    bool blend = S.blendOn & 1, chunk = packSolid && mode == QUADS && t && !O.lighting && S.depthTest;
    if (chunk) packCounts[name] += count;
    chunk = chunk && name == packAtlas;
    if (!packPhase) {
        packSky(m, mode, count);
        if (!chunk || blend || !S.depthMask) return nullptr;
        packLamp = m->a[AT_TEX + 2].on ? 2 : m->a[AT_TEX + 1].on && m->a[AT_TEX + 1].buf != (m->a[AT_VERTEX].buf ? m->a[AT_VERTEX].buf->extra : nullptr) ? 1 : 0;
        if (!packBegin(m->a[AT_VERTEX].buf)) return nullptr;
    }
    auto program = [&](int which) {
        if (which != P_TERRAIN && which != P_WATER) packThing(m, count);
        return packProgram(packWorld, which);
    };
    packNormals(m, mode, count);
    packFixed = 3;
    if (packPhase == 3) {
        if (line || point || shapeOf(mode) != 2) return nullptr;
        // The game paints water over the whole view, and so does the shader
        if (blend && t && !O.lighting && N.inWater == 1) { packSkip = true; return nullptr; }
        if (!t) return nullptr;
        if (blend && S.bf[1] == GL_ONE) { packSame = true; return program(P_GLINT_HAND); }
        if (packLamp) {
            float l[4];
            memcpy(l, O.now[AT_TEX + packLamp], 16);
            if (m->a[AT_TEX + packLamp].on) fetch(m->a[AT_TEX + packLamp], 0, l);
            packEyeLight(l[1] / 240);
        } else {
            float x, y;
            packLevel(std::max(O.now[AT_COLOR][0], std::max(O.now[AT_COLOR][1], O.now[AT_COLOR][2])), &x, &y);
            packEyeLight(y);
        }
        return program(P_HAND);
    }
    if (line || point || shapeOf(mode) != 2) return nullptr;
    if (!t) {
        // Before Alpha the sky is a wide sheet over everything
        if (levelQuad(m, mode, count, 60)) packSkip = true;
        return nullptr;
    }
    if (blend && S.bf[0] == GL_DST_COLOR) { packFixed = 4; return nullptr; }  // cracks in a block that is being broken
    if (chunk) {
        if (blend) packLate();
        if (!packExtra(m, count, t, blend)) return program(blend ? P_WATER : P_TERRAIN);
        Buf *b = m->a[AT_VERTEX].buf;
        if (blend || !S.depthMask) return program(blend ? P_WATER : P_TERRAIN);
        float rel[3], origin[3];
        packOrigin(topOf(0), N.viewInverse, rel);
        for (int i = 0; i < 3; i++) origin[i] = floorf((N.eye[i] + rel[i]) * 8 + 0.5f) / 8;
        Chunk *&c = packChunks[b];
        if (!c) c = new Chunk{{}, mode, 0, {}, b->changed - 1, 0};
        if (c->changed != b->changed || c->count != count) c->v = *m, c->mode = mode, c->count = count, c->changed = b->changed;
        memcpy(c->origin, origin, 12);
        c->seen = packPicture;
        return program(P_TERRAIN);
    }
    // Clouds: stretched to twelve blocks, or wide sheets
    const float *mv = topOf(0).m;
    float wide = length3(mv), high = length3(mv + 4);
    if (!O.lighting && ((wide > 11 && wide < 13 && high < 2) || levelQuad(m, mode, count, 31))) { packSkip = true; return nullptr; }
    if (blend && !S.depthMask && !O.lighting && packPhase == 1 && levelQuad(m, mode, count, 0)) { packSkip = true; return nullptr; }  // the round shadow under animals
    if (blend && S.bf[1] == GL_ONE) { packSame = true; return program(P_GLINT); }  // the shimmer of enchanted things, eyes in the dark
    if (blend && !O.lighting && t->h == t->w * 4 && t->w % 64 == 0) {
        packLate();
        for (const Cell &c : t->cells) if (c.a) { packSnow = c.r > c.b * 0.8f; break; }
        return program(P_WEATHER);
    }
    if (O.lighting && packPhase == 1) packRemember(m, mode, count, name);
    if (packPhase == 1) return program(O.lighting || packSolid ? P_ENTITY : P_DUST);
    return program(O.lighting ? P_ENTITY_LATE : P_PARTICLES);
}

// Attributes that are the same for a whole draw: light and color of an animal before Beta 1.8, the light from 1.15 on
static void packConstants(float (*c)[4]) {
    if (packLamp == 2) memcpy(c[AT_TEX + 1], O.now[AT_TEX + 2], 16);
    if (!packLamp) {
        float bright = std::max(0.02f, std::max(c[AT_COLOR][0], std::max(c[AT_COLOR][1], c[AT_COLOR][2]))), x, y;
        packLevel(bright, &x, &y);
        for (int i = 0; i < 3; i++) c[AT_COLOR][i] /= bright;
        c[AT_TEX + 1][0] = x * 0.9375f + 0.03125f, c[AT_TEX + 1][1] = y * 0.9375f + 0.03125f, c[AT_TEX + 1][2] = 0, c[AT_TEX + 1][3] = 1;
    }
    memset(c[AT_KIND], 0, 16), memset(c[AT_MIDDLE], 0, 16);
}
// Half a pixel to the side in every picture (jitter() of lib/common.glsl), for the built-in programs
static void packJitter(float *o) {
    static const float at[8][2] = {{0, -0.1667f}, {-0.25f, 0.1667f}, {0.25f, -0.3889f}, {-0.375f, -0.0556f}, {0.125f, 0.2778f}, {-0.125f, -0.2778f}, {0.375f, 0.0556f}, {-0.4375f, 0.3889f}};
    bool hand = packPhase == 3;
    o[0] = hand ? 0 : at[N.frame % 8][0] * 2 / N.w, o[1] = hand ? 0 : at[N.frame % 8][1] * 2 / N.h;
}
