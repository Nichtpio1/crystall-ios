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

    // Cleanroom 0.7 asks for these; they do nothing
    public static SDL_Surface SDL_ConvertSurface(SDL_Surface a0, int a1) { return null; }
    public static SDL_Surface SDL_CreateSurface(int a0, int a1, int a2) { return null; }
    public static SDL_Surface SDL_LoadBMP_IO(long a0, boolean a1) { return null; }
    public static SDL_Surface SDL_LoadPNG_IO(long a0, boolean a1) { return null; }
    public static SDL_Surface SDL_LoadSurface(java.lang.CharSequence a0) { return null; }
    public static boolean SDL_LockSurface(SDL_Surface a0) { return false; }
    public static boolean SDL_MUSTLOCK(SDL_Surface a0) { return false; }
    public static boolean SDL_SavePNG_IO(SDL_Surface a0, long a1, boolean a2) { return false; }
    public static void SDL_UnlockSurface(SDL_Surface a0) {  }
    public static void nSDL_DestroySurface(long a0) {  }
}
