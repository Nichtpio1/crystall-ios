package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDLTouch {
    public static java.lang.String SDL_GetTouchDeviceName(long a0) { return null; }
    public static int SDL_GetTouchDeviceType(long a0) { return 0; }
    public static java.nio.LongBuffer SDL_GetTouchDevices() { return null; }
    public static org.lwjgl.PointerBuffer SDL_GetTouchFingers(long a0) { return null; }
}
