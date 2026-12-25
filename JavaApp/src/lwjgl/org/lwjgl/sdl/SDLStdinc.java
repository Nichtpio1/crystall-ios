package org.lwjgl.sdl;

import java.nio.Buffer;
import java.nio.IntBuffer;

import org.lwjgl.PointerBuffer;
import org.lwjgl.system.MemoryUtil;

public final class SDLStdinc {
    private SDLStdinc() {}

    public static void SDL_free(Buffer mem) {
        if (mem != null) SDLShim.free(MemoryUtil.memAddress0(mem));
    }

    public static void SDL_free(IntBuffer mem) {
        if (mem != null) SDLShim.free(MemoryUtil.memAddress0(mem));
    }

    public static void SDL_free(PointerBuffer mem) {
        if (mem != null) SDLShim.free(mem.address0());
    }

    public static void SDL_free(long mem) {
        SDLShim.free(mem);
    }

    // Cleanroom 0.7 asks for these; they do nothing
    public static void SDL_free(java.nio.ByteBuffer a0) {  }
    public static void SDL_free(java.nio.LongBuffer a0) {  }
    public static int SDL_setenv_unsafe(java.lang.CharSequence a0, java.lang.CharSequence a1, int a2) { return 0; }
}
