package org.lwjgl.sdl;

public final class SDLMisc {
    private SDLMisc() {}

    public static boolean SDL_OpenURL(CharSequence url) {
        return SDLShim.fail("Opening links is not supported in-game on Crystall");
    }
}
