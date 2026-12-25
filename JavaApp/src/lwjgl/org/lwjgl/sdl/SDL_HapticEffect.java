package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDL_HapticEffect {
    public static SDL_HapticEffect calloc(org.lwjgl.system.MemoryStack a0) { return new SDL_HapticEffect(); }
    public SDL_HapticLeftRight leftright() { return new SDL_HapticLeftRight(); }
    public SDL_HapticEffect type(short a0) { return new SDL_HapticEffect(); }
}
