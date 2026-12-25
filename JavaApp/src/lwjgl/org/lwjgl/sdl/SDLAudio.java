package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDLAudio {
    public static boolean SDL_GetAudioDeviceFormat(int a0, SDL_AudioSpec a1, java.nio.IntBuffer a2) { return false; }
    public static java.lang.String SDL_GetAudioDeviceName(int a0) { return null; }
    public static java.lang.String SDL_GetAudioFormatName(int a0) { return null; }
    public static java.nio.IntBuffer SDL_GetAudioPlaybackDevices() { return null; }
    public static java.nio.IntBuffer SDL_GetAudioRecordingDevices() { return null; }
    public static boolean SDL_IsAudioDevicePhysical(int a0) { return false; }
}
