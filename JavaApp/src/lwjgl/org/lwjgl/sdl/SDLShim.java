package org.lwjgl.sdl;

import java.nio.ByteBuffer;
import java.nio.DoubleBuffer;
import java.util.ArrayDeque;
import java.util.HashMap;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.Map;

import org.lwjgl.glfw.GLFW;
import org.lwjgl.glfw.GLFWCharCallback;
import org.lwjgl.glfw.GLFWCursorPosCallback;
import org.lwjgl.glfw.GLFWFramebufferSizeCallback;
import org.lwjgl.glfw.GLFWKeyCallback;
import org.lwjgl.glfw.GLFWMouseButtonCallback;
import org.lwjgl.glfw.GLFWScrollCallback;
import org.lwjgl.glfw.GLFWWindowSizeCallback;
import org.lwjgl.system.MemoryUtil;

import static org.lwjgl.system.MemoryUtil.*;

/**
 * Crystall's SDL3 emulation (Minecraft 26.3+ moved from GLFW to SDL3).
 *
 * There is no real SDL3 on iOS here: every SDL call is answered in Java on top of the
 * existing GLFW emulation, which already owns the EGL context and receives touch, mouse
 * and keyboard input from the native UIKit side. GLFW callbacks are turned into SDL
 * events and handed out by {@link SDLEvents#SDL_PollEvent}.
 */
final class SDLShim {

    private SDLShim() {}

    // ---- event types (SDL_EventType) ----
    static final int EVENT_QUIT = 0x100;
    static final int EVENT_WINDOW_SHOWN = 0x202;
    static final int EVENT_WINDOW_RESIZED = 0x206;
    static final int EVENT_WINDOW_PIXEL_SIZE_CHANGED = 0x207;
    static final int EVENT_WINDOW_FOCUS_GAINED = 0x20E;
    static final int EVENT_WINDOW_ENTER_FULLSCREEN = 0x217;
    static final int EVENT_WINDOW_LEAVE_FULLSCREEN = 0x218;
    static final int EVENT_KEY_DOWN = 0x300;
    static final int EVENT_KEY_UP = 0x301;
    static final int EVENT_TEXT_INPUT = 0x303;
    static final int EVENT_MOUSE_MOTION = 0x400;
    static final int EVENT_MOUSE_BUTTON_DOWN = 0x401;
    static final int EVENT_MOUSE_BUTTON_UP = 0x402;
    static final int EVENT_MOUSE_WHEEL = 0x403;

    static final long WINDOW_FULLSCREEN = 0x1L;
    static final long WINDOW_OPENGL = 0x2L;
    static final long WINDOW_HIDDEN = 0x8L;
    static final long WINDOW_INPUT_FOCUS = 0x200L;
    static final long WINDOW_MOUSE_FOCUS = 0x400L;
    static final long WINDOW_MOUSE_RELATIVE_MODE = 0x8000L;
    static final long WINDOW_VULKAN = 0x10000000L;
    static final long WINDOW_METAL = 0x20000000L;

    static final int DISPLAY_ID = 1;
    /** One id for all windows, as they all are the game view. */
    static final int WINDOW_ID = 1;
    static final int PIXELFORMAT_XRGB8888 = 0x16161804;

    // ---- state ----
    static final Object LOCK = new Object();
    static final long START_NANOS = System.nanoTime();

    /** LWJGL hands strings over as NUL-terminated UTF-8 buffers too; null stays null. */
    static String text(ByteBuffer buffer) {
        if (buffer == null) return null;
        int start = buffer.position(), end = start;
        while (end < buffer.limit() && buffer.get(end) != 0) end++;
        byte[] bytes = new byte[end - start];
        for (int i = 0; i < bytes.length; i++) bytes[i] = buffer.get(start + i);
        return new String(bytes, java.nio.charset.StandardCharsets.UTF_8);
    }

    static String error = "";
    /**
     * The one real GLFW window. On iOS it is the EGL surface of the game view, and only one
     * surface can exist per view, so it is created once and never destroyed.
     */
    static long glfwWindow;
    /** glfwWindow is the CAMetalLayer itself, without an OpenGL context. */
    private static boolean metalWindow;
    /** The SDL window the game treats as its main window (events are reported for it). */
    static long window;
    /** The SDL window that was last made current with SDL_GL_MakeCurrent. */
    static long currentWindow;
    /**
     * Every SDL window the game created, with its flags. Minecraft 26.3 creates a hidden
     * utility window, a hidden test window (destroyed right away) and then the real window;
     * all of them share {@link #glfwWindow}.
     */
    private static final Map<Long, Long> windows = new LinkedHashMap<Long, Long>();
    private static long nextHandle = 0x4352590000L;
    static boolean fullscreen;
    static boolean relativeMouse;
    static boolean textInput;
    static final Map<Integer, Integer> glAttributes = new HashMap<Integer, Integer>();

    static final ByteBuffer keyboardState = ByteBuffer.allocateDirect(SDLKeys.SCANCODE_COUNT);
    static short modState;
    static int mouseButtons;
    static float mouseX, mouseY;
    /** Where the pointer was when the game took hold of the mouse: there it stays on the screen until it lets go. */
    static float grabX, grabY;
    static boolean mouseKnown;

    private static final ArrayDeque<Ev> queue = new ArrayDeque<Ev>();

    // Native UTF-8 strings handed out through events; freed a while later.
    private static final long[] stringRing = new long[64];
    private static int stringRingPos;

    // Keep the GLFW callbacks reachable.
    private static GLFWKeyCallback keyCallback;
    private static GLFWCharCallback charCallback;
    private static GLFWCursorPosCallback cursorCallback;
    private static GLFWMouseButtonCallback buttonCallback;
    private static GLFWScrollCallback scrollCallback;
    private static GLFWFramebufferSizeCallback framebufferCallback;
    private static GLFWWindowSizeCallback windowSizeCallback;

    static final class Ev {
        int type;
        int i1, i2, i3;     // scancode/key/mod, button, data1/data2
        boolean flag;       // repeat / down
        float f1, f2, f3, f4;
        String text;
    }

    static boolean fail(String message) {
        error = message;
        return false;
    }

    static int windowWidth() {
        return GLFW.mGLFWWindowWidth > 0 ? GLFW.mGLFWWindowWidth : 1;
    }

    static int windowHeight() {
        return GLFW.mGLFWWindowHeight > 0 ? GLFW.mGLFWWindowHeight : 1;
    }

    static void push(Ev ev) {
        synchronized (LOCK) {
            queue.addLast(ev);
        }
    }

    static void pushSimple(int type, int data1, int data2) {
        Ev ev = new Ev();
        ev.type = type;
        ev.i1 = data1;
        ev.i2 = data2;
        push(ev);
    }

    static Ev poll() {
        synchronized (LOCK) {
            return queue.pollFirst();
        }
    }

    static boolean isEmpty() {
        synchronized (LOCK) {
            return queue.isEmpty();
        }
    }

    static void flush(int minType, int maxType) {
        synchronized (LOCK) {
            Iterator<Ev> it = queue.iterator();
            while (it.hasNext()) {
                int t = it.next().type;
                if (t >= minType && t <= maxType) it.remove();
            }
        }
    }

    static void pump() {
        if (glfwWindow != 0) {
            try {
                GLFW.glfwPollEvents();
            } catch (Throwable t) {
                t.printStackTrace();
            }
        }
    }

    static long nativeString(String s) {
        ByteBuffer buf = memUTF8(s, true);
        long address = memAddress(buf);
        synchronized (LOCK) {
            long old = stringRing[stringRingPos];
            if (old != 0) nmemFree(old);
            stringRing[stringRingPos] = address;
            stringRingPos = (stringRingPos + 1) % stringRing.length;
        }
        return address;
    }

    // ---- window ----

    static long metalLayer() {
        return metalWindow ? glfwWindow : 0L;
    }

    static long createWindow(CharSequence title, int w, int h, long flags) {
        if ((flags & WINDOW_VULKAN) != 0) {
            fail("Vulkan windows are not supported on Crystall, use OpenGL");
            return 0L;
        }
        // Crystall Metal draws on the layer itself; OpenGL needs a context for it
        boolean metal = (flags & WINDOW_METAL) != 0;
        if (glfwWindow != 0 && metal != metalWindow) {
            glfwWindow = 0;
        }
        if (glfwWindow == 0) {
            GLFW.glfwInit();
            GLFW.glfwWindowHint(GLFW.GLFW_CLIENT_API, metal ? GLFW.GLFW_NO_API : GLFW.GLFW_OPENGL_API);
            metalWindow = metal;
            long real = GLFW.glfwCreateWindow(w, h, title == null ? "Minecraft" : title, 0L, 0L);
            if (real == 0L) {
                fail("Could not create the OpenGL surface");
                return 0L;
            }
            glfwWindow = real;
            installCallbacks(real);
            GLFW.glfwShowWindow(real);
        }

        boolean hidden = (flags & WINDOW_HIDDEN) != 0;
        long handle;
        synchronized (LOCK) {
            nextHandle += 0x100;
            handle = nextHandle;
            windows.put(handle, flags);
        }
        if (!hidden || window == 0 || isHidden(window)) {
            window = handle;
        }
        if (!hidden) {
            if (title != null) setTitle(title);
            pushSimple(EVENT_WINDOW_SHOWN, 0, 0);
            pushSimple(EVENT_WINDOW_FOCUS_GAINED, 0, 0);
        }
        return handle;
    }

    static void destroyWindow(long handle) {
        synchronized (LOCK) {
            if (windows.remove(handle) == null) return;
            if (currentWindow == handle) currentWindow = 0;
            if (window == handle) {
                // Fall back to the newest remaining window, preferring a visible one.
                long fallback = 0;
                for (Map.Entry<Long, Long> e : windows.entrySet()) {
                    if (fallback == 0 || (e.getValue() & WINDOW_HIDDEN) == 0) fallback = e.getKey();
                }
                window = fallback;
            }
        }
        // glfwWindow stays alive: destroying it would leave the EGL surface bound to the
        // game view, and the next window could not create a new one (EGL_BAD_ALLOC).
    }

    static boolean isWindow(long handle) {
        if (handle == 0) return false;
        synchronized (LOCK) {
            return windows.containsKey(handle);
        }
    }

    static boolean isHidden(long handle) {
        synchronized (LOCK) {
            Long flags = windows.get(handle);
            return flags != null && (flags & WINDOW_HIDDEN) != 0;
        }
    }

    static void setHidden(long handle, boolean hidden) {
        boolean becameVisible;
        synchronized (LOCK) {
            Long flags = windows.get(handle);
            if (flags == null) return;
            becameVisible = !hidden && (flags & WINDOW_HIDDEN) != 0;
            windows.put(handle, hidden ? (flags | WINDOW_HIDDEN) : (flags & ~WINDOW_HIDDEN));
            if (becameVisible && (window == 0 || isHidden(window))) window = handle;
        }
        if (becameVisible) {
            pushSimple(EVENT_WINDOW_SHOWN, 0, 0);
            pushSimple(EVENT_WINDOW_FOCUS_GAINED, 0, 0);
        }
    }

    static void setTitle(CharSequence title) {
        if (glfwWindow == 0 || title == null) return;
        try {
            GLFW.glfwSetWindowTitle(glfwWindow, title);
        } catch (Throwable ignored) {
        }
    }

    private static void installCallbacks(long handle) {
        keyCallback = GLFWKeyCallback.create((win, key, scancode, action, mods) -> onKey(key, action));
        charCallback = GLFWCharCallback.create((win, codepoint) -> onChar(codepoint));
        cursorCallback = GLFWCursorPosCallback.create((win, x, y) -> onCursor((float) x, (float) y));
        buttonCallback = GLFWMouseButtonCallback.create((win, button, action, mods) -> onButton(button, action));
        scrollCallback = GLFWScrollCallback.create((win, dx, dy) -> onScroll((float) dx, (float) dy));
        framebufferCallback = GLFWFramebufferSizeCallback.create((win, w, h) -> pushSimple(EVENT_WINDOW_PIXEL_SIZE_CHANGED, w, h));
        windowSizeCallback = GLFWWindowSizeCallback.create((win, w, h) -> pushSimple(EVENT_WINDOW_RESIZED, w, h));

        GLFW.glfwSetKeyCallback(handle, keyCallback);
        GLFW.glfwSetCharCallback(handle, charCallback);
        GLFW.glfwSetCursorPosCallback(handle, cursorCallback);
        GLFW.glfwSetMouseButtonCallback(handle, buttonCallback);
        GLFW.glfwSetScrollCallback(handle, scrollCallback);
        GLFW.glfwSetFramebufferSizeCallback(handle, framebufferCallback);
        GLFW.glfwSetWindowSizeCallback(handle, windowSizeCallback);
    }

    // ---- input from the GLFW bridge ----

    private static void onKey(int glfwKey, int action) {
        int scancode = SDLKeys.scancodeFromGlfw(glfwKey);
        if (scancode == 0) return;
        boolean down = action != GLFW.GLFW_RELEASE;
        keyboardState.put(scancode, (byte) (down ? 1 : 0));

        int modBit = SDLKeys.modifierBit(scancode);
        if (modBit != 0) {
            modState = (short) (down ? (modState | modBit) : (modState & ~modBit));
        } else if (scancode == SDLKeys.SCANCODE_CAPSLOCK && down && action == GLFW.GLFW_PRESS) {
            modState ^= SDLKeys.KMOD_CAPS;
        }

        Ev ev = new Ev();
        ev.type = down ? EVENT_KEY_DOWN : EVENT_KEY_UP;
        ev.i1 = scancode;
        ev.i2 = SDLKeys.keyFromScancode(scancode, modState);
        ev.i3 = modState & 0xFFFF;
        ev.flag = action == GLFW.GLFW_REPEAT;
        push(ev);
    }

    private static void onChar(int codepoint) {
        if (!textInput || codepoint < 0x20 || codepoint == 0x7F) return;
        Ev ev = new Ev();
        ev.type = EVENT_TEXT_INPUT;
        ev.text = new String(Character.toChars(codepoint));
        push(ev);
    }

    private static void onCursor(float x, float y) {
        float dx = mouseKnown ? x - mouseX : 0f;
        float dy = mouseKnown ? y - mouseY : 0f;
        mouseX = x;
        mouseY = y;
        mouseKnown = true;
        Ev ev = new Ev();
        ev.type = EVENT_MOUSE_MOTION;
        ev.f1 = x;
        ev.f2 = y;
        ev.f3 = dx;
        ev.f4 = dy;
        push(ev);
    }

    private static void onButton(int glfwButton, int action) {
        int button;
        switch (glfwButton) {
            case 0: button = 1; break; // left
            case 1: button = 3; break; // right
            case 2: button = 2; break; // middle
            default: button = glfwButton + 1; break;
        }
        boolean down = action != GLFW.GLFW_RELEASE;
        int bit = 1 << (button - 1);
        mouseButtons = down ? (mouseButtons | bit) : (mouseButtons & ~bit);
        Ev ev = new Ev();
        ev.type = down ? EVENT_MOUSE_BUTTON_DOWN : EVENT_MOUSE_BUTTON_UP;
        ev.i1 = button;
        ev.flag = down;
        ev.f1 = mouseX;
        ev.f2 = mouseY;
        push(ev);
    }

    private static void onScroll(float dx, float dy) {
        Ev ev = new Ev();
        ev.type = EVENT_MOUSE_WHEEL;
        ev.f1 = dx;
        ev.f2 = dy;
        ev.f3 = mouseX;
        ev.f4 = mouseY;
        push(ev);
    }

    static void setRelativeMouse(long handle, boolean enabled) {
        if (enabled && !relativeMouse) {
            grabX = mouseX;
            grabY = mouseY;
        }
        relativeMouse = enabled;
        // The next motion event after a grab change must not count as movement.
        mouseKnown = false;
        if (glfwWindow != 0 && isWindow(handle)) {
            GLFW.glfwSetInputMode(glfwWindow, GLFW.GLFW_CURSOR, enabled ? GLFW.GLFW_CURSOR_DISABLED : GLFW.GLFW_CURSOR_NORMAL);
        }
    }

    static void warpMouse(long handle, float x, float y) {
        if (glfwWindow != 0 && isWindow(handle)) {
            try {
                GLFW.glfwSetCursorPos(glfwWindow, x, y);
            } catch (Throwable t) {
                // older native bridges may not implement it
            }
        }
        mouseX = x;
        mouseY = y;
        mouseKnown = true;
    }

    static void refreshMousePosition() {
        if (glfwWindow == 0) return;
        try {
            DoubleBuffer x = memAllocDouble(1);
            DoubleBuffer y = memAllocDouble(1);
            try {
                GLFW.glfwGetCursorPos(glfwWindow, x, y);
                mouseX = (float) x.get(0);
                mouseY = (float) y.get(0);
            } finally {
                memFree(x);
                memFree(y);
            }
        } catch (Throwable t) {
            // keep the last known position
        }
    }

    // ---- GL attributes ----

    static boolean setGLAttribute(int attr, int value) {
        glAttributes.put(attr, value);
        switch (attr) {
            case 17: // SDL_GL_CONTEXT_MAJOR_VERSION
                GLFW.glfwWindowHint(GLFW.GLFW_CONTEXT_VERSION_MAJOR, value);
                break;
            case 18: // SDL_GL_CONTEXT_MINOR_VERSION
                GLFW.glfwWindowHint(GLFW.GLFW_CONTEXT_VERSION_MINOR, value);
                break;
            case 20: // SDL_GL_CONTEXT_PROFILE_MASK
                if (value == 1) GLFW.glfwWindowHint(GLFW.GLFW_OPENGL_PROFILE, GLFW.GLFW_OPENGL_CORE_PROFILE);
                break;
            default:
                break;
        }
        return true;
    }

    static int getGLAttribute(int attr) {
        Integer v = glAttributes.get(attr);
        if (v != null) return v;
        switch (attr) {
            case 0: case 1: case 2: case 3: return 8;   // RED/GREEN/BLUE/ALPHA size
            case 4: return 32;                          // BUFFER_SIZE
            case 5: return 1;                           // DOUBLEBUFFER
            case 6: return 24;                          // DEPTH_SIZE
            case 7: return 8;                           // STENCIL_SIZE
            case 15: return 1;                          // ACCELERATED_VISUAL
            case 17: return 3;                          // CONTEXT_MAJOR_VERSION
            case 18: return 3;                          // CONTEXT_MINOR_VERSION
            case 20: return 1;                          // CONTEXT_PROFILE_MASK (core)
            default: return 0;
        }
    }

    static long nanos() {
        return System.nanoTime() - START_NANOS;
    }

    static void free(long address) {
        if (address != 0L) MemoryUtil.nmemFree(address);
    }
}
