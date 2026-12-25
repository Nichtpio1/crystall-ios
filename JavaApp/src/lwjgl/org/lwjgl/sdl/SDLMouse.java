package org.lwjgl.sdl;

import java.nio.FloatBuffer;

public final class SDLMouse {
    private SDLMouse() {}

    private static final long CURSOR = 1L;

    public static int SDL_GetMouseState(FloatBuffer x, FloatBuffer y) {
        if (!SDLShim.relativeMouse) SDLShim.refreshMousePosition();
        if (x != null) x.put(x.position(), SDLShim.mouseX);
        if (y != null) y.put(y.position(), SDLShim.mouseY);
        return SDLShim.mouseButtons;
    }

    public static int SDL_GetGlobalMouseState(FloatBuffer x, FloatBuffer y) {
        // The game view always covers the whole screen, so window == global coordinates.
        return SDL_GetMouseState(x, y);
    }

    public static int SDL_GetRelativeMouseState(FloatBuffer x, FloatBuffer y) {
        if (x != null) x.put(x.position(), 0f);
        if (y != null) y.put(y.position(), 0f);
        return SDLShim.mouseButtons;
    }

    public static boolean SDL_SetWindowRelativeMouseMode(long window, boolean enabled) {
        SDLShim.setRelativeMouse(window, enabled);
        return true;
    }

    public static boolean SDL_GetWindowRelativeMouseMode(long window) {
        return SDLShim.relativeMouse;
    }

    public static void SDL_WarpMouseInWindow(long window, float x, float y) {
        SDLShim.warpMouse(window, x, y);
    }

    public static long SDL_CreateSystemCursor(int id) {
        return CURSOR;
    }

    public static long SDL_GetDefaultCursor() {
        return CURSOR;
    }

    public static long SDL_GetCursor() {
        return CURSOR;
    }

    public static boolean SDL_SetCursor(long cursor) {
        return true;
    }

    public static void SDL_DestroyCursor(long cursor) {}

    public static boolean SDL_ShowCursor() {
        return true;
    }

    public static boolean SDL_HideCursor() {
        return true;
    }

    // Cleanroom 0.7 asks for these; they do nothing
    public static long SDL_CreateColorCursor(SDL_Surface a0, int a1, int a2) { return 0; }
    public static boolean SDL_CursorVisible() { return false; }
}
