package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDL_ClipboardDataCallback implements SDL_ClipboardDataCallbackI {
    public static SDL_ClipboardDataCallback create(SDL_ClipboardDataCallbackI a0) { return new SDL_ClipboardDataCallback(); }
    public void free() {  }
}
