package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDL_AudioSpec {
    public static SDL_AudioSpec calloc(org.lwjgl.system.MemoryStack a0) { return new SDL_AudioSpec(); }
    public int channels() { return 0; }
    public int format() { return 0; }
    public int freq() { return 0; }
}
