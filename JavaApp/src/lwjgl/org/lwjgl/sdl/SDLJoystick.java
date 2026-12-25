package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDLJoystick {
    public static void SDL_CloseJoystick(long a0) {  }
    public static short SDL_GetJoystickAxis(long a0, int a1) { return 0; }
    public static boolean SDL_GetJoystickBall(long a0, int a1, java.nio.IntBuffer a2, java.nio.IntBuffer a3) { return false; }
    public static boolean SDL_GetJoystickButton(long a0, int a1) { return false; }
    public static int SDL_GetJoystickConnectionState(long a0) { return 0; }
    public static short SDL_GetJoystickFirmwareVersion(long a0) { return 0; }
    public static SDL_GUID SDL_GetJoystickGUID(long a0, SDL_GUID a1) { return null; }
    public static byte SDL_GetJoystickHat(long a0, int a1) { return 0; }
    public static java.lang.String SDL_GetJoystickName(long a0) { return null; }
    public static java.lang.String SDL_GetJoystickPath(long a0) { return null; }
    public static int SDL_GetJoystickPlayerIndex(long a0) { return 0; }
    public static int SDL_GetJoystickPowerInfo(long a0, java.nio.IntBuffer a1) { return 0; }
    public static short SDL_GetJoystickProduct(long a0) { return 0; }
    public static short SDL_GetJoystickProductVersion(long a0) { return 0; }
    public static java.lang.String SDL_GetJoystickSerial(long a0) { return null; }
    public static int SDL_GetJoystickType(long a0) { return 0; }
    public static short SDL_GetJoystickVendor(long a0) { return 0; }
    public static java.nio.IntBuffer SDL_GetJoysticks() { return null; }
    public static int SDL_GetNumJoystickAxes(long a0) { return 0; }
    public static int SDL_GetNumJoystickBalls(long a0) { return 0; }
    public static int SDL_GetNumJoystickButtons(long a0) { return 0; }
    public static int SDL_GetNumJoystickHats(long a0) { return 0; }
    public static boolean SDL_IsJoystickVirtual(int a0) { return false; }
    public static boolean SDL_JoystickConnected(long a0) { return false; }
    public static long SDL_OpenJoystick(int a0) { return 0; }
    public static boolean SDL_RumbleJoystick(long a0, short a1, short a2, int a3) { return false; }
    public static boolean SDL_RumbleJoystickTriggers(long a0, short a1, short a2, int a3) { return false; }
    public static boolean SDL_SetJoystickLED(long a0, byte a1, byte a2, byte a3) { return true; }
    public static boolean SDL_SetJoystickPlayerIndex(long a0, int a1) { return true; }
}
