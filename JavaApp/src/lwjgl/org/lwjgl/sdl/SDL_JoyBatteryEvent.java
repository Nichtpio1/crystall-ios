package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDL_JoyBatteryEvent {
    public int percent() { return 0; }
    public int state() { return 0; }
    public long timestamp() { return 0; }
    public int which() { return 0; }
}
