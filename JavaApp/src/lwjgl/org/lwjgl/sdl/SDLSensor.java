package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDLSensor {
    public static void SDL_CloseSensor(long a0) {  }
    public static boolean SDL_GetSensorData(long a0, java.nio.FloatBuffer a1) { return false; }
    public static java.lang.String SDL_GetSensorName(long a0) { return null; }
    public static int SDL_GetSensorType(long a0) { return 0; }
    public static java.nio.IntBuffer SDL_GetSensors() { return null; }
    public static long SDL_OpenSensor(int a0) { return 0; }
}
