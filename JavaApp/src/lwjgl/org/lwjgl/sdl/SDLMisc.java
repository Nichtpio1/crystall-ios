package org.lwjgl.sdl;

import java.nio.ByteBuffer;

public final class SDLMisc {
    private SDLMisc() {}

    public static boolean SDL_OpenURL(CharSequence url) {
        return SDLShim.fail("Opening links is not supported in-game on Crystall");
    }

    // The same functions taking NUL-terminated UTF-8 buffers, as LWJGL also offers them

    public static boolean SDL_OpenURL(ByteBuffer url) {
        return SDL_OpenURL(SDLShim.text(url));
    }
}
