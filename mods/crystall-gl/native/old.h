// ---------------------------------------------------------------- what OpenGL could before 3.2 (part of gl.mm): the state
//
// Minecraft before 1.17 has no shaders of its own for the world. It says "this light, this fog, this texture" and OpenGL's
// built-in ones draw it. Metal has none, so old.inc writes a small shader for every combination that is asked for.
// Only when CRYSTALL_GL_OLD is set: newer versions ask for an OpenGL without all this.

static bool compat;

// Crystall's own look (look.inc): on or off, where the water lies in the picture of all blocks (0 unknown, 1 as from
// Infdev to 1.4, 2 as in Classic), and what the shaders of old.inc hear of the time and the daylight
static bool look;
static int lookAtlas;
static float lookNumbers[4] = {0, 1, 0, 0};
// The Crystall shader for all this (pack.inc). It takes the place of look.inc as long as its programs can be made
static bool pack, packInside, packSkip, packSolid;  // on; at its own work; leave this draw out; the corners stay in memory
static bool packSame;                               // the draw lies exactly on what is there already
static int packPhase, packFixed, packLamp;          // 1: the solid world, 2: water and what follows, 3: the hand
static Fbo *packFrom, *packInto;                    // where the game draws its world, and where it goes instead
static void packForget(Buf *b);
static void packCells(Tex *t, int x, int y, int w, int h, const uint8_t *p, int64_t row);
static bool packClear(GLbitfield bits);
static void lookBeforeDraw();
static void lookBeforeClear();
static void lookPictureDone();

enum { COMPILE = 0x1300, COMPILE_AND_EXECUTE = 0x1301, QUADS = 7, QUAD_STRIP = 8, POLYGON = 9, OLD_UNITS = 8, LIGHTS = 8 };
// The places of the old attributes, where other drivers have them too
enum { AT_VERTEX = 0, AT_LINE = 1, AT_NORMAL = 2, AT_COLOR = 3, AT_COLOR2 = 4, AT_FOG = 5, AT_TEX = 8 };

struct Mat {
    float m[16] = {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1};
};
struct TexEnv {
    uint16_t mode = 0x2100, rgb = 0x2100, alpha = 0x2100;
    uint16_t srcRgb[3] = {0x1702, 0x8578, 0x8576}, srcAlpha[3] = {0x1702, 0x8578, 0x8576}, opRgb[3] = {0x300, 0x300, 0x302}, opAlpha[3] = {0x302, 0x302, 0x302};
    float scaleRgb = 1, scaleAlpha = 1, color[4] = {0, 0, 0, 0};
};
struct TexGen {
    bool on[4] = {};
    uint16_t mode[4] = {0x2400, 0x2400, 0x2400, 0x2400};
    float object[4][4] = {{1, 0, 0, 0}, {0, 1, 0, 0}}, eye[4][4] = {{1, 0, 0, 0}, {0, 1, 0, 0}};
};
struct Light {
    float ambient[4] = {0, 0, 0, 1}, diffuse[4] = {0, 0, 0, 1}, position[4] = {0, 0, 1, 0}, fade[4] = {1, 0, 0, 0};
};

static struct Old {
    std::vector<Mat> stack[2 + OLD_UNITS];  // model and view, projection, one for every texture
    GLenum matrixMode = 0x1700;
    float now[ATTRIBUTES][4];               // glColor, glNormal, glTexCoord
    bool tex2d[OLD_UNITS] = {};
    TexEnv env[OLD_UNITS];
    TexGen gen[OLD_UNITS];
    bool alphaOn = false, fogOn = false, lighting = false, colorMaterial = false, normalize = false, rescale = false, lightOn[LIGHTS] = {};
    GLenum alphaFunc = GL_ALWAYS, fogMode = 0x800, fogDistance = 0x855C, shade = 0x1D01, materialMode = 0x1602;
    float alphaRef = 0, fogColor[4] = {0, 0, 0, 0}, fogDensity = 1, fogStart = 0, fogEnd = 1;
    Light light[LIGHTS];
    float sceneAmbient[4] = {0.2f, 0.2f, 0.2f, 1}, matAmbient[4] = {0.2f, 0.2f, 0.2f, 1}, matDiffuse[4] = {0.8f, 0.8f, 0.8f, 1}, matEmission[4] = {0, 0, 0, 1};
    float lineWidth = 1, pointSize = 1;
    int client = 0;                         // glClientActiveTexture
    uint64_t serial = 1;                    // goes up with every number that a shader is given
} &O = *new Old;

// ---- lists: calls that are kept and repeated

static GLenum recording;  // 0, COMPILE or COMPILE_AND_EXECUTE
static void record(std::function<void()> f);
#define REC(call) if (__builtin_expect(recording != 0, 0)) { record([=] { call; }); if (recording == COMPILE) return; }

// ---- for the time of one draw: what draws instead of the program and the arrays that are bound

static Prog *drawProg;
static Vao *drawVao;
static const float (*drawConstant)[4];

static bool oldArrays(GLenum mode, GLint first, GLsizei count);
static bool oldElements(GLenum mode, GLsizei count, GLenum type, uint64_t off, GLint base);
static bool *oldFlag(GLenum what);
static int oldNumbers(GLenum what, double *out);
