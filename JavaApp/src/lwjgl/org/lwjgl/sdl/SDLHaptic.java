package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDLHaptic {
    public static void SDL_CloseHaptic(long a0) {  }
    public static int SDL_CreateHapticEffect(long a0, SDL_HapticEffect a1) { return 0; }
    public static void SDL_DestroyHapticEffect(long a0, int a1) {  }
    public static int SDL_GetHapticFeatures(long a0) { return 0; }
    public static int SDL_GetHapticID(long a0) { return 0; }
    public static java.lang.String SDL_GetHapticName(long a0) { return null; }
    public static java.nio.IntBuffer SDL_GetHaptics() { return null; }
    public static int SDL_GetMaxHapticEffects(long a0) { return 0; }
    public static int SDL_GetNumHapticAxes(long a0) { return 0; }
    public static boolean SDL_HapticRumbleSupported(long a0) { return false; }
    public static boolean SDL_InitHapticRumble(long a0) { return true; }
    public static boolean SDL_IsJoystickHaptic(long a0) { return false; }
    public static boolean SDL_IsMouseHaptic() { return false; }
    public static long SDL_OpenHaptic(int a0) { return 0; }
    public static long SDL_OpenHapticFromJoystick(long a0) { return 0; }
    public static long SDL_OpenHapticFromMouse() { return 0; }
    public static boolean SDL_PauseHaptic(long a0) { return false; }
    public static boolean SDL_PlayHapticRumble(long a0, float a1, int a2) { return false; }
    public static boolean SDL_ResumeHaptic(long a0) { return false; }
    public static boolean SDL_RunHapticEffect(long a0, int a1, int a2) { return false; }
    public static boolean SDL_SetHapticAutocenter(long a0, int a1) { return true; }
    public static boolean SDL_SetHapticGain(long a0, int a1) { return true; }
    public static boolean SDL_StopHapticEffect(long a0, int a1) { return false; }
    public static boolean SDL_StopHapticEffects(long a0) { return false; }
    public static boolean SDL_StopHapticRumble(long a0) { return false; }
    public static boolean SDL_UpdateHapticEffect(long a0, int a1, SDL_HapticEffect a2) { return false; }
}
