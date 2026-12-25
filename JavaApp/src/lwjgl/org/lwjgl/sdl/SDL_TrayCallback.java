package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDL_TrayCallback implements SDL_TrayCallbackI {
    public static SDL_TrayCallback create(SDL_TrayCallbackI a0) { return new SDL_TrayCallback(); }
    public void free() {  }
}
