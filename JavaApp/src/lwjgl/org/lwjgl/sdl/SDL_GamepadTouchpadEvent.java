package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDL_GamepadTouchpadEvent {
    public int finger() { return 0; }
    public float pressure() { return 0; }
    public long timestamp() { return 0; }
    public int touchpad() { return 0; }
    public int which() { return 0; }
    public float x() { return 0; }
    public float y() { return 0; }
}
