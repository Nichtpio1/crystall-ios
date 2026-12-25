package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDL_PathInfo {
    public static SDL_PathInfo calloc(org.lwjgl.system.MemoryStack a0) { return new SDL_PathInfo(); }
    public long access_time() { return 0; }
    public long create_time() { return 0; }
    public long modify_time() { return 0; }
    public long size() { return 0; }
    public int type() { return 0; }
}
