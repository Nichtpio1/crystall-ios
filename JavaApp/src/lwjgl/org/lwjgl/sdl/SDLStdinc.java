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
}
