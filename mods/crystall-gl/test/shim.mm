// Only for the test build: GLFW with windows that belong to Crystall GL instead of OpenGL, and hands that play by themselves.
// Everything else goes to the GLFW the game brings (this library passes its functions on).
// Copyright (C) 2026 Nichtpino1. GPL-3.0-or-later, see LICENSE in the repository.
#import <AppKit/AppKit.h>
#import <QuartzCore/CAMetalLayer.h>
#include <dlfcn.h>
#include <unistd.h>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

#define OUT extern "C" __attribute__((visibility("default")))
struct GLFWwindow;
extern "C" int CrystallGLAttach(void *);
extern "C" void CrystallGLCurrent(int);
extern "C" void CrystallGLInterval(int);
extern "C" void CrystallGLSwap(void);
extern "C" int CrystallGLPictures(void);
extern "C" int CrystallGLSave(const char *);

static void *real(const char *name) {
    static void *lib = dlopen(getenv("REAL_GLFW"), RTLD_NOW | RTLD_GLOBAL);
    void *f = lib ? dlsym(lib, name) : nullptr;
    if (!f) fprintf(stderr, "[Shim] no %s: %s\n", name, dlerror()), abort();
    return f;
}
#define REAL(name, type) static auto name##_ = (type)real(#name)

typedef void (*KeyFn)(GLFWwindow *, int, int, int, int);
typedef void (*CharFn)(GLFWwindow *, unsigned, int);
typedef void (*PlainCharFn)(GLFWwindow *, unsigned);
typedef void (*ButtonFn)(GLFWwindow *, int, int, int);
typedef void (*PosFn)(GLFWwindow *, double, double);
typedef void (*FocusFn)(GLFWwindow *, int);
static KeyFn keyFn;
static CharFn charFn;
static PlainCharFn plainCharFn;
static ButtonFn buttonFn;
static PosFn posFn;
static FocusFn focusFn;
static GLFWwindow *window, *current;
static bool grabbed;

OUT GLFWwindow *glfwCreateWindow(int w, int h, const char *title, void *monitor, GLFWwindow *share) {
    REAL(glfwCreateWindow, GLFWwindow *(*)(int, int, const char *, void *, GLFWwindow *));
    REAL(glfwDefaultWindowHints, void (*)());
    REAL(glfwWindowHint, void (*)(int, int));
    REAL(glfwGetCocoaWindow, NSWindow *(*)(GLFWwindow *));
    glfwDefaultWindowHints_();
    glfwWindowHint_(0x00022001, 0);  // no OpenGL
    GLFWwindow *n = glfwCreateWindow_(w, h, title, nullptr, nullptr);
    if (!n) return n;
    window = n;
    NSView *v = glfwGetCocoaWindow_(n).contentView;
    CAMetalLayer *l = [CAMetalLayer layer];
    v.layer = l;
    v.wantsLayer = YES;
    l.contentsScale = v.window.backingScaleFactor;
    if (!CrystallGLAttach((__bridge void *)l)) fprintf(stderr, "[Shim] no Metal\n");
    return n;
}
// The screen as the test says it (SCREEN=1024x640): Minecraft before 1.6 makes its picture that large
struct VideoMode { int width, height, red, green, blue, rate; };
OUT const VideoMode *glfwGetVideoMode(void *monitor) {
    REAL(glfwGetVideoMode, const VideoMode *(*)(void *));
    static VideoMode mode;
    mode = *glfwGetVideoMode_(monitor);
    if (const char *screen = getenv("SCREEN")) sscanf(screen, "%dx%d", &mode.width, &mode.height);
    return &mode;
}
OUT void glfwWindowHint(int, int) {}
OUT void glfwWindowHintString(int, const char *) {}
OUT void glfwMakeContextCurrent(GLFWwindow *w) { current = w; CrystallGLCurrent(w != nullptr); }
OUT GLFWwindow *glfwGetCurrentContext(void) { return current; }
// Minecraft before 1.13 takes this for milliseconds, as Crystall's window gives it
OUT uint64_t glfwGetTimerValue(void) { return (uint64_t)(CFAbsoluteTimeGetCurrent() * 1000); }
OUT uint64_t glfwGetTimerFrequency(void) { return 1000; }
OUT void glfwSwapInterval(int n) { CrystallGLInterval(n); }
OUT int glfwExtensionSupported(const char *) { return 0; }
OUT void *glfwGetProcAddress(const char *name) { return dlsym(RTLD_DEFAULT, name); }
OUT void glfwSetInputMode(GLFWwindow *w, int mode, int value) {
    if (mode == 0x00033001) grabbed = value == 0x00034003;
}

#define CALLBACK(name, type, to) \
    OUT type name(GLFWwindow *w, type f) { REAL(name, type (*)(GLFWwindow *, type)); to = f; return name##_(w, f); }
CALLBACK(glfwSetKeyCallback, KeyFn, keyFn)
CALLBACK(glfwSetCharModsCallback, CharFn, charFn)
CALLBACK(glfwSetCharCallback, PlainCharFn, plainCharFn)
CALLBACK(glfwSetMouseButtonCallback, ButtonFn, buttonFn)
CALLBACK(glfwSetCursorPosCallback, PosFn, posFn)
CALLBACK(glfwSetWindowFocusCallback, FocusFn, focusFn)

typedef void (*ErrorFn)(int, const char *);
static ErrorFn errorFn;
static void onError(int code, const char *text) {
    if (code == 0x1000c) return;  // "windows have no icons on macOS": only this newer GLFW says so, and 1.17 stops there
    fprintf(stderr, "[Shim] GLFW error %x: %s\n", code, text ? text : "");
    if (errorFn) errorFn(code, text);
}
OUT ErrorFn glfwSetErrorCallback(ErrorFn f) {
    REAL(glfwSetErrorCallback, ErrorFn (*)(ErrorFn));
    ErrorFn before = errorFn;
    errorFn = f;
    glfwSetErrorCallback_(f ? onError : nullptr);
    return before;
}

// ---- the script: one command per line, see play.py

static double now() { return CFAbsoluteTimeGetCurrent(); }
static void key(int k, bool down) { if (keyFn) keyFn(window, k, 0, down, 0); }

static void step() {
    static std::vector<std::string> lines;
    static size_t at;
    static double until, since;
    static int from;
    static bool read;
    if (!read) {
        read = true;
        std::ifstream f(getenv("SCRIPT"));
        for (std::string l; std::getline(f, l);) lines.push_back(l);
    }
    if (!window || at >= lines.size() || now() < until) return;
    std::istringstream l(lines[at]);
    std::string what, rest;
    l >> what;
    if (!since) {
        since = now();
        from = CrystallGLPictures();
        fprintf(stderr, "[Shim] %s\n", lines[at].c_str());
    }
    double waited = now() - since;
    bool done = true;
    if (what == "wait") {
        double s;
        l >> s;
        done = waited >= s;
    } else if (what == "focus") {
        if (focusFn) focusFn(window, 1);
    } else if (what == "ingame") {
        // Until the game holds the mouse, but not forever
        done = grabbed || waited > 150;
        if (done && !grabbed) fprintf(stderr, "[Shim] NOT IN THE GAME\n");
    } else if (what == "click") {
        REAL(glfwGetWindowSize, void (*)(GLFWwindow *, int *, int *));
        double x, y;
        int w, h;
        l >> x >> y;
        glfwGetWindowSize_(window, &w, &h);
        x = x * w / 1280, y = y * h / 640;
        // Held for a moment, like a finger: lists before 1.9 look only whether it is down
        static bool down;
        if (!down) {
            if (posFn) posFn(window, x - 1, y), posFn(window, x, y);
            if (buttonFn) buttonFn(window, 0, 1, 0);
            down = true;
        }
        done = waited >= 0.25;
        if (done) {
            if (buttonFn) buttonFn(window, 0, 0, 0);
            down = false;
        }
    } else if (what == "key") {
        int k;
        l >> k;
        key(k, true), key(k, false);
    } else if (what == "hold" || what == "release") {
        int k;
        l >> k;
        key(k, what == "hold");
    } else if (what == "text") {
        std::getline(l, rest);
        for (size_t i = 1; i < rest.size(); i++) {
            if (charFn) charFn(window, rest[i], 0);
            else if (plainCharFn) plainCharFn(window, rest[i]);
        }
    } else if (what == "save") {
        l >> rest;
        fprintf(stderr, "[Shim] picture %s %s\n", rest.c_str(), CrystallGLSave(rest.c_str()) ? "ok" : "FAILED");
    } else if (what == "time") {
        l >> rest;
        done = waited >= 5;
        if (done) fprintf(stderr, "[Shim] TIME %s: %.0f fps\n", rest.c_str(), (CrystallGLPictures() - from) / waited);
    } else if (what == "quit") {
        REAL(glfwSetWindowShouldClose, void (*)(GLFWwindow *, int));
        glfwSetWindowShouldClose_(window, 1);
        // Before 1.6 the game thinks it is an applet and never asks whether its window should close
        if (getenv("SCREEN")) fflush(nullptr), _exit(0);
    }
    if (done) at++, since = 0, until = now() + 0.15;
}

OUT void glfwPollEvents(void) {
    REAL(glfwPollEvents, void (*)());
    glfwPollEvents_();
    step();
}
OUT void glfwSwapBuffers(GLFWwindow *) { CrystallGLSwap(); }
