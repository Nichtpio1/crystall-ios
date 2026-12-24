// The bridge to Crystall GL (mods/crystall-gl): Minecraft's OpenGL drawn directly with Metal, without EGL or OpenGL ES.
#import <Foundation/Foundation.h>
#import "SurfaceViewController.h"

#include <dlfcn.h>
#include "bridge_tbl.h"
#include "mtl_bridge.h"
#include "utils.h"

static int (*attach)(void *layer);
static void (*current)(int on);
static void (*away)(int now);
static void (*interval)(int n);
static void (*swap)(void);

static bool mtl_init() {
    void *lib = dlopen("@rpath/" RENDERER_NAME_CRYSTALL_GL, RTLD_GLOBAL);
    if (!lib) {
        NSLog(@"[CrystallGL] %s", dlerror());
        return false;
    }
    attach = dlsym(lib, "CrystallGLAttach");
    current = dlsym(lib, "CrystallGLCurrent");
    away = dlsym(lib, "CrystallGLAway");
    interval = dlsym(lib, "CrystallGLInterval");
    swap = dlsym(lib, "CrystallGLSwap");
    // iOS ends an app that draws while nobody sees it
    void (^now)(NSNotification *) = ^(NSNotification *n) { away([n.name isEqualToString:UIApplicationDidEnterBackgroundNotification]); };
    for (NSString *name in @[UIApplicationDidEnterBackgroundNotification, UIApplicationWillEnterForegroundNotification])
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:now];
    return true;
}

static basic_render_window_t *mtl_init_context(basic_render_window_t *share) {
    if (!attach || !attach((__bridge void *)SurfaceViewController.surface.layer)) return NULL;
    return calloc(1, sizeof(basic_render_window_t));
}

static void mtl_make_current(basic_render_window_t *bundle) {
    currentBundle = bundle;
    current(bundle != NULL);
}

static void mtl_swap_buffers() { swap(); }
static void mtl_swap_interval(int n) { interval(n); }

static void mtl_terminate() {
    current(0);
    free(currentBundle);
    currentBundle = NULL;
}

void set_mtl_bridge_tbl() {
    br_init = mtl_init;
    br_init_context = mtl_init_context;
    br_make_current = mtl_make_current;
    br_swap_buffers = mtl_swap_buffers;
    br_swap_interval = mtl_swap_interval;
    br_terminate = mtl_terminate;
}
