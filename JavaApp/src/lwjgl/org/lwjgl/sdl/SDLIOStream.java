package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDLIOStream {
    public static boolean SDL_CloseIO(long a0) { return false; }
    public static long SDL_GetIOSize(long a0) { return 0; }
    public static long SDL_IOFromConstMem(java.nio.ByteBuffer a0) { return 0; }
    public static long SDL_IOFromDynamicMem() { return 0; }
    public static long SDL_ReadIO(long a0, java.nio.ByteBuffer a1) { return 0; }
    public static long SDL_SeekIO(long a0, long a1, int a2) { return 0; }
}
