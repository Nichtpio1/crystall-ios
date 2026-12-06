package org.lwjgl.sdl;

public final class SDLError {
    private SDLError() {}

    public static String SDL_GetError() {
        return SDLShim.error;
    }

    public static boolean SDL_ClearError() {
        SDLShim.error = "";
        return true;
    }
}
