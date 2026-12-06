package org.lwjgl.sdl;

public final class SDLTimer {
    private SDLTimer() {}

    public static long SDL_GetTicksNS() {
        return SDLShim.nanos();
    }

    public static long SDL_GetTicks() {
        return SDLShim.nanos() / 1000000L;
    }

    public static long SDL_GetPerformanceCounter() {
        return System.nanoTime();
    }

    public static long SDL_GetPerformanceFrequency() {
        return 1000000000L;
    }
}
