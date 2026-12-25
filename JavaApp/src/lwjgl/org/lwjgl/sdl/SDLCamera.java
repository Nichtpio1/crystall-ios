package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDLCamera {
    public static SDL_Surface SDL_AcquireCameraFrame(long a0, java.nio.LongBuffer a1) { return null; }
    public static void SDL_CloseCamera(long a0) {  }
    public static boolean SDL_GetCameraFormat(long a0, SDL_CameraSpec a1) { return false; }
    public static java.lang.String SDL_GetCameraName(int a0) { return null; }
    public static int SDL_GetCameraPermissionState(long a0) { return 0; }
    public static int SDL_GetCameraPosition(int a0) { return 0; }
    public static org.lwjgl.PointerBuffer SDL_GetCameraSupportedFormats(int a0) { return null; }
    public static java.nio.IntBuffer SDL_GetCameras() { return null; }
    public static long SDL_OpenCamera(int a0, SDL_CameraSpec a1) { return 0; }
    public static void SDL_ReleaseCameraFrame(long a0, SDL_Surface a1) {  }
}
