package org.lwjgl.sdl;

import java.nio.ByteBuffer;

import java.nio.IntBuffer;

import org.lwjgl.PointerBuffer;
import org.lwjgl.glfw.GLFW;
import org.lwjgl.opengl.GL;
import org.lwjgl.system.FunctionProvider;
import org.lwjgl.system.Library;
import org.lwjgl.system.macosx.DynamicLinkLoader;
import org.lwjgl.system.macosx.MacOSXLibraryDL;

import static org.lwjgl.system.MemoryUtil.*;

/**
 * Window, display and OpenGL context functions. There is exactly one window (the game view)
 * and one display (the device screen); the OpenGL context is the one owned by the GLFW bridge.
 */
public final class SDLVideo {
    private SDLVideo() {}

    private static SDL_DisplayMode displayMode;

    private static float refreshRate() {
        try {
            return Float.parseFloat(System.getProperty("UIScreen.maximumFramesPerSecond", "60"));
        } catch (NumberFormatException e) {
            return 60f;
        }
    }

    private static synchronized SDL_DisplayMode currentMode() {
        if (displayMode == null) {
            displayMode = SDL_DisplayMode.calloc();
        }
        displayMode.displayID(SDLShim.DISPLAY_ID)
            .format(SDLShim.PIXELFORMAT_XRGB8888)
            .w(SDLShim.windowWidth())
            .h(SDLShim.windowHeight())
            .pixel_density(1f)
            .refresh_rate(refreshRate())
            .refresh_rate_numerator((int) refreshRate())
            .refresh_rate_denominator(1);
        return displayMode;
    }

    private static boolean isWindow(long window) {
        return SDLShim.isWindow(window);
    }

    // ---- video driver / displays ----

    public static String SDL_GetCurrentVideoDriver() {
        return "uikit";
    }

    public static int SDL_GetNumVideoDrivers() {
        return 1;
    }

    public static String SDL_GetVideoDriver(int index) {
        return index == 0 ? "uikit" : null;
    }

    public static IntBuffer SDL_GetDisplays() {
        IntBuffer displays = memAllocInt(2);
        displays.put(0, SDLShim.DISPLAY_ID).put(1, 0);
        return memIntBuffer(memAddress(displays), 1);
    }

    public static int SDL_GetPrimaryDisplay() {
        return SDLShim.DISPLAY_ID;
    }

    public static String SDL_GetDisplayName(int displayID) {
        return "Built-in Display";
    }

    public static boolean SDL_GetDisplayBounds(int displayID, SDL_Rect rect) {
        rect.x(0).y(0).w(SDLShim.windowWidth()).h(SDLShim.windowHeight());
        return true;
    }

    public static boolean SDL_GetDisplayUsableBounds(int displayID, SDL_Rect rect) {
        return SDL_GetDisplayBounds(displayID, rect);
    }

    public static float SDL_GetDisplayContentScale(int displayID) {
        return 1f;
    }

    public static PointerBuffer SDL_GetFullscreenDisplayModes(int displayID) {
        PointerBuffer modes = memAllocPointer(2);
        modes.put(0, currentMode().address()).put(1, 0L);
        return memPointerBuffer(modes.address0(), 1);
    }

    public static boolean SDL_GetClosestFullscreenDisplayMode(int displayID, int w, int h, float refresh_rate, boolean include_high_density_modes, SDL_DisplayMode closest) {
        memCopy(currentMode().address(), closest.address(), SDL_DisplayMode.SIZEOF);
        return true;
    }

    public static SDL_DisplayMode SDL_GetDesktopDisplayMode(int displayID) {
        return currentMode();
    }

    public static SDL_DisplayMode SDL_GetCurrentDisplayMode(int displayID) {
        return currentMode();
    }

    public static int SDL_GetDisplayForWindow(long window) {
        return SDLShim.DISPLAY_ID;
    }

    // ---- windows ----

    public static long SDL_CreateWindow(CharSequence title, int w, int h, long flags) {
        return SDLShim.createWindow(title, w, h, flags);
    }

    public static void SDL_DestroyWindow(long window) {
        SDLShim.destroyWindow(window);
    }

    public static long SDL_GetWindowFlags(long window) {
        long flags = SDLShim.WINDOW_OPENGL;
        if (SDLShim.isHidden(window)) {
            flags |= SDLShim.WINDOW_HIDDEN;
        } else {
            flags |= SDLShim.WINDOW_INPUT_FOCUS | SDLShim.WINDOW_MOUSE_FOCUS;
        }
        if (SDLShim.fullscreen) flags |= SDLShim.WINDOW_FULLSCREEN;
        if (SDLShim.relativeMouse) flags |= SDLShim.WINDOW_MOUSE_RELATIVE_MODE;
        return flags;
    }

    public static float SDL_GetWindowPixelDensity(long window) {
        return 1f;
    }

    public static float SDL_GetWindowDisplayScale(long window) {
        return 1f;
    }

    public static boolean SDL_GetWindowSize(long window, IntBuffer w, IntBuffer h) {
        if (w != null) w.put(w.position(), SDLShim.windowWidth());
        if (h != null) h.put(h.position(), SDLShim.windowHeight());
        return true;
    }

    public static boolean SDL_GetWindowSizeInPixels(long window, IntBuffer w, IntBuffer h) {
        return SDL_GetWindowSize(window, w, h);
    }

    public static boolean SDL_GetWindowPosition(long window, IntBuffer x, IntBuffer y) {
        if (x != null) x.put(x.position(), 0);
        if (y != null) y.put(y.position(), 0);
        return true;
    }

    public static boolean SDL_SetWindowPosition(long window, int x, int y) {
        return true;
    }

    public static boolean SDL_SetWindowSize(long window, int w, int h) {
        // The game view always fills the screen; report the real size back.
        SDLShim.pushSimple(SDLShim.EVENT_WINDOW_RESIZED, SDLShim.windowWidth(), SDLShim.windowHeight());
        SDLShim.pushSimple(SDLShim.EVENT_WINDOW_PIXEL_SIZE_CHANGED, SDLShim.windowWidth(), SDLShim.windowHeight());
        return true;
    }

    public static boolean SDL_SetWindowMinimumSize(long window, int w, int h) {
        return true;
    }

    public static boolean SDL_SetWindowMaximumSize(long window, int w, int h) {
        return true;
    }

    public static boolean SDL_SetWindowTitle(long window, CharSequence title) {
        if (isWindow(window) && !SDLShim.isHidden(window)) {
            SDLShim.setTitle(title);
        }
        return true;
    }

    public static boolean SDL_SetWindowIcon(long window, SDL_Surface icon) {
        return true;
    }

    public static boolean SDL_SetWindowBordered(long window, boolean bordered) {
        return true;
    }

    public static boolean SDL_SetWindowResizable(long window, boolean resizable) {
        return true;
    }

    public static boolean SDL_ShowWindow(long window) {
        SDLShim.setHidden(window, false);
        return true;
    }

    public static boolean SDL_HideWindow(long window) {
        SDLShim.setHidden(window, true);
        return true;
    }

    public static boolean SDL_RaiseWindow(long window) {
        return true;
    }

    public static boolean SDL_MaximizeWindow(long window) {
        return true;
    }

    public static boolean SDL_MinimizeWindow(long window) {
        return true;
    }

    public static boolean SDL_RestoreWindow(long window) {
        return true;
    }

    public static boolean SDL_SyncWindow(long window) {
        return true;
    }

    public static boolean SDL_SetWindowMouseGrab(long window, boolean grabbed) {
        return true;
    }

    public static boolean SDL_SetWindowFullscreen(long window, boolean fullscreen) {
        if (SDLShim.fullscreen != fullscreen) {
            SDLShim.fullscreen = fullscreen;
            SDLShim.pushSimple(fullscreen ? SDLShim.EVENT_WINDOW_ENTER_FULLSCREEN : SDLShim.EVENT_WINDOW_LEAVE_FULLSCREEN, 0, 0);
        }
        return true;
    }

    public static boolean SDL_SetWindowFullscreenMode(long window, SDL_DisplayMode mode) {
        return true;
    }

    /** null means "borderless desktop fullscreen", which is what the iOS game view is. */
    public static SDL_DisplayMode SDL_GetWindowFullscreenMode(long window) {
        return null;
    }

    // ---- OpenGL ----

    public static boolean SDL_GL_LoadLibrary(CharSequence path) {
        return true;
    }

    public static void SDL_GL_UnloadLibrary() {}

    // Minecraft 26.4 hands SDL_GL_GetProcAddress to GL.create() as OpenGL's function lookup, so asking
    // GL.getFunctionProvider() here would ask this very function again, endlessly. The functions come
    // straight from the renderer library Crystall picked (org.lwjgl.opengl.libname) instead.
    private static FunctionProvider glLibrary;
    private static final ThreadLocal<Boolean> lookingUp = ThreadLocal.withInitial(() -> false);

    private static synchronized FunctionProvider glLibrary() {
        if (glLibrary == null) {
            String name = System.getProperty("org.lwjgl.opengl.libname");
            try {
                if (name != null && !name.isEmpty()) glLibrary = Library.loadNative(SDLVideo.class, "org.lwjgl.opengl", name);
            } catch (Throwable t) {
                System.err.println("[SDL] Could not open " + name + ": " + t);
            }
            if (glLibrary == null) glLibrary = new MacOSXLibraryDL("Crystall", DynamicLinkLoader.RTLD_DEFAULT);
        }
        return glLibrary;
    }

    public static long SDL_GL_GetProcAddress(CharSequence proc) {
        try {
            long address = glLibrary().getFunctionAddress(proc);
            if (address != 0L || lookingUp.get()) return address;
            // Not in the library itself: whatever OpenGL loader is set up already (not this one)
            FunctionProvider provider = GL.getFunctionProvider();
            if (provider == null) return 0L;
            lookingUp.set(true);
            try {
                return provider.getFunctionAddress(proc);
            } finally {
                lookingUp.set(false);
            }
        } catch (Throwable t) {
            SDLShim.fail("OpenGL is not loaded: " + t);
            return 0L;
        }
    }

    public static boolean SDL_GL_ExtensionSupported(CharSequence extension) {
        return false;
    }

    public static void SDL_GL_ResetAttributes() {
        SDLShim.glAttributes.clear();
    }

    public static boolean SDL_GL_SetAttribute(int attr, int value) {
        return SDLShim.setGLAttribute(attr, value);
    }

    public static boolean SDL_GL_GetAttribute(int attr, IntBuffer value) {
        value.put(value.position(), SDLShim.getGLAttribute(attr));
        return true;
    }

    public static long SDL_GL_CreateContext(long window) {
        if (!isWindow(window)) {
            SDLShim.fail("Invalid window");
            return 0L;
        }
        // The GLFW bridge created the one EGL context together with the real window;
        // every SDL window shares it.
        GLFW.glfwMakeContextCurrent(SDLShim.glfwWindow);
        SDLShim.currentWindow = window;
        return SDLShim.glfwWindow;
    }

    public static boolean SDL_GL_MakeCurrent(long window, long context) {
        if (context == 0L) {
            GLFW.glfwMakeContextCurrent(0L);
            SDLShim.currentWindow = 0L;
            return true;
        }
        if (SDLShim.glfwWindow == 0L) {
            return SDLShim.fail("No OpenGL context");
        }
        if (GLFW.glfwGetCurrentContext() != SDLShim.glfwWindow) {
            GLFW.glfwMakeContextCurrent(SDLShim.glfwWindow);
        }
        SDLShim.currentWindow = window;
        return true;
    }

    public static long SDL_GL_GetCurrentWindow() {
        return SDLShim.currentWindow != 0L ? SDLShim.currentWindow : SDLShim.window;
    }

    public static long SDL_GL_GetCurrentContext() {
        return GLFW.glfwGetCurrentContext();
    }

    public static boolean SDL_GL_DestroyContext(long context) {
        return true;
    }

    public static boolean SDL_GL_SetSwapInterval(int interval) {
        GLFW.glfwSwapInterval(interval);
        return true;
    }

    public static boolean SDL_GL_GetSwapInterval(IntBuffer interval) {
        interval.put(interval.position(), 1);
        return true;
    }

    public static boolean SDL_GL_SwapWindow(long window) {
        if (SDLShim.glfwWindow == 0L) return SDLShim.fail("No window");
        GLFW.glfwSwapBuffers(SDLShim.glfwWindow);
        return true;
    }

    // The same functions taking NUL-terminated UTF-8 buffers, as LWJGL also offers them

    public static long SDL_CreateWindow(ByteBuffer title, int w, int h, long flags) {
        return SDL_CreateWindow(SDLShim.text(title), w, h, flags);
    }

    public static boolean SDL_SetWindowTitle(long window, ByteBuffer title) {
        return SDL_SetWindowTitle(window, SDLShim.text(title));
    }

    public static boolean SDL_GL_LoadLibrary(ByteBuffer path) {
        return SDL_GL_LoadLibrary(SDLShim.text(path));
    }

    public static long SDL_GL_GetProcAddress(ByteBuffer proc) {
        return SDL_GL_GetProcAddress(SDLShim.text(proc));
    }

    public static boolean SDL_GL_ExtensionSupported(ByteBuffer extension) {
        return SDL_GL_ExtensionSupported(SDLShim.text(extension));
    }

    /** The id every event carries (SDLEvents). Cleanroom 0.7 ignores events with another one. */
    public static int SDL_GetWindowID(long window) {
        return isWindow(window) ? SDLShim.WINDOW_ID : 0;
    }

    // Cleanroom 0.7 asks for these; they do nothing
    public static final int SDL_WINDOWPOS_CENTERED = 0x2FFF0000;
    public static boolean SDL_FlashWindow(long a0, int a1) { return true; }
    public static int SDL_GetSystemTheme() { return 0; }
    public static int SDL_GetWindowProperties(long a0) { return 0; }
    public static boolean SDL_SetWindowAlwaysOnTop(long a0, boolean a1) { return true; }
    public static boolean SDL_SetWindowOpacity(long a0, float a1) { return true; }
    public static boolean SDL_SetWindowProgressState(long a0, int a1) { return true; }
    public static boolean SDL_SetWindowProgressValue(long a0, float a1) { return true; }
}
