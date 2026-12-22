package org.lwjgl.sdl;

/** On iOS the window is drawn on one Metal layer, which exists already: Crystall Metal gets that one. */
public class SDLMetal {
    protected SDLMetal() {
        throw new UnsupportedOperationException();
    }

    public static long SDL_Metal_CreateView(long window) {
        return SDLShim.metalLayer();
    }

    public static long SDL_Metal_GetLayer(long view) {
        return view;
    }

    public static void SDL_Metal_DestroyView(long view) {
    }
}
