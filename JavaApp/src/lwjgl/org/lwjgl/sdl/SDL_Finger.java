package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDL_Finger {
    public static SDL_Finger createSafe(long a0) { return new SDL_Finger(); }
    public long id() { return 0; }
    public float pressure() { return 0; }
    public float x() { return 0; }
    public float y() { return 0; }
}
