package org.lwjgl.sdl;

import static org.lwjgl.system.MemoryUtil.*;

public final class SDLPixels {
    private SDLPixels() {}

    private static SDL_PixelFormatDetails details;

    public static synchronized SDL_PixelFormatDetails SDL_GetPixelFormatDetails(int format) {
        if (details == null) {
            details = SDL_PixelFormatDetails.calloc();
            details.bits_per_pixel((byte) 32).bytes_per_pixel((byte) 4)
                .Rmask(0x00FF0000).Gmask(0x0000FF00).Bmask(0x000000FF).Amask(0)
                .Rbits((byte) 8).Gbits((byte) 8).Bbits((byte) 8).Abits((byte) 0)
                .Rshift((byte) 16).Gshift((byte) 8).Bshift((byte) 0).Ashift((byte) 0);
        }
        details.format(format);
        return details;
    }

    public static String SDL_GetPixelFormatName(int format) {
        return "SDL_PIXELFORMAT_XRGB8888";
    }

    // Cleanroom 0.7 asks for these; they do nothing
    public static int SDL_BITSPERPIXEL(int a0) { return 0; }
}
