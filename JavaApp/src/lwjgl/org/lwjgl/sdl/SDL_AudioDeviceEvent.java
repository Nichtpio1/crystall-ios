package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDL_AudioDeviceEvent {
    public boolean recording() { return false; }
    public long timestamp() { return 0; }
    public int which() { return 0; }
}
