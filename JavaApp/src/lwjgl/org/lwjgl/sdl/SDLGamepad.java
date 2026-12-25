package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDLGamepad {
    public static void SDL_CloseGamepad(long a0) {  }
    public static boolean SDL_GamepadConnected(long a0) { return false; }
    public static boolean SDL_GamepadHasAxis(long a0, int a1) { return false; }
    public static boolean SDL_GamepadHasButton(long a0, int a1) { return false; }
    public static boolean SDL_GamepadHasSensor(long a0, int a1) { return false; }
    public static boolean SDL_GamepadSensorEnabled(long a0, int a1) { return false; }
    public static short SDL_GetGamepadAxis(long a0, int a1) { return 0; }
    public static boolean SDL_GetGamepadButton(long a0, int a1) { return false; }
    public static int SDL_GetGamepadButtonLabel(long a0, int a1) { return 0; }
    public static short SDL_GetGamepadFirmwareVersion(long a0) { return 0; }
    public static java.lang.String SDL_GetGamepadMapping(long a0) { return null; }
    public static java.lang.String SDL_GetGamepadName(long a0) { return null; }
    public static int SDL_GetGamepadPlayerIndex(long a0) { return 0; }
    public static boolean SDL_GetGamepadSensorData(long a0, int a1, java.nio.FloatBuffer a2) { return false; }
    public static java.lang.String SDL_GetGamepadSerial(long a0) { return null; }
    public static boolean SDL_GetGamepadTouchpadFinger(long a0, int a1, int a2, java.nio.ByteBuffer a3, java.nio.FloatBuffer a4, java.nio.FloatBuffer a5, java.nio.FloatBuffer a6) { return false; }
    public static int SDL_GetGamepadType(long a0) { return 0; }
    public static java.nio.IntBuffer SDL_GetGamepads() { return null; }
    public static int SDL_GetNumGamepadTouchpadFingers(long a0, int a1) { return 0; }
    public static int SDL_GetNumGamepadTouchpads(long a0) { return 0; }
    public static long SDL_OpenGamepad(int a0) { return 0; }
    public static boolean SDL_RumbleGamepad(long a0, short a1, short a2, int a3) { return false; }
    public static boolean SDL_RumbleGamepadTriggers(long a0, short a1, short a2, int a3) { return false; }
    public static boolean SDL_SetGamepadLED(long a0, byte a1, byte a2, byte a3) { return true; }
    public static boolean SDL_SetGamepadPlayerIndex(long a0, int a1) { return true; }
    public static boolean SDL_SetGamepadSensorEnabled(long a0, int a1, boolean a2) { return true; }
}
