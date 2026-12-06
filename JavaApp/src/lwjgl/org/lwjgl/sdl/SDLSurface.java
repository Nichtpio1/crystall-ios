package org.lwjgl.sdl;

import java.nio.ByteBuffer;

import static org.lwjgl.system.MemoryUtil.*;

public final class SDLSurface {
    private SDLSurface() {}

    public static SDL_Surface SDL_CreateSurfaceFrom(int width, int height, int format, ByteBuffer pixels, int pitch) {
        SDL_Surface surface = SDL_Surface.calloc();
        surface.format(format).w(width).h(height).pitch(pitch).pixels(memAddressSafe(pixels)).refcount(1);
        return surface;
    }

    public static boolean SDL_AddSurfaceAlternateImage(SDL_Surface surface, SDL_Surface image) {
        return true;
    }

    public static void SDL_DestroySurface(SDL_Surface surface) {
        if (surface != null) surface.free();
    }
}
