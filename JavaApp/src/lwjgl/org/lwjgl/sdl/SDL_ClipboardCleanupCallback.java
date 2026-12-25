package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDL_ClipboardCleanupCallback implements SDL_ClipboardCleanupCallbackI {
    public static SDL_ClipboardCleanupCallback create(SDL_ClipboardCleanupCallbackI a0) { return new SDL_ClipboardCleanupCallback(); }
    public void free() {  }
}
