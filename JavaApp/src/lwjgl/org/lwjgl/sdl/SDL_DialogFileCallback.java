package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDL_DialogFileCallback implements SDL_DialogFileCallbackI {
    public static SDL_DialogFileCallback create(SDL_DialogFileCallbackI a0) { return new SDL_DialogFileCallback(); }
    public void free() {  }
}
