package org.lwjgl.sdl;

public final class SDLLog {
    private SDLLog() {}

    public static void SDL_SetLogOutputFunction(SDL_LogOutputFunctionI callback, long userdata) {}

    public static void SDL_SetLogPriorities(int priority) {}

    public static void SDL_SetLogPriority(int category, int priority) {}
}
