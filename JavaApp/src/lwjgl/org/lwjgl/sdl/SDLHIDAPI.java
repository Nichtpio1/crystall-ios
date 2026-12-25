package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDLHIDAPI {
    public static int SDL_hid_close(long a0) { return 0; }
    public static int SDL_hid_device_change_count() { return 0; }
    public static SDL_hid_device_info SDL_hid_enumerate(short a0, short a1) { return null; }
    public static int SDL_hid_exit() { return 0; }
    public static void SDL_hid_free_enumeration(SDL_hid_device_info a0) {  }
    public static SDL_hid_device_info SDL_hid_get_device_info(long a0) { return null; }
    public static int SDL_hid_get_feature_report(long a0, java.nio.ByteBuffer a1) { return 0; }
    public static int SDL_hid_init() { return 0; }
    public static long SDL_hid_open(short a0, short a1, java.lang.CharSequence a2) { return 0; }
    public static long SDL_hid_open_path(java.lang.CharSequence a0) { return 0; }
    public static int SDL_hid_read(long a0, java.nio.ByteBuffer a1) { return 0; }
    public static int SDL_hid_read_timeout(long a0, java.nio.ByteBuffer a1, int a2) { return 0; }
    public static int SDL_hid_send_feature_report(long a0, java.nio.ByteBuffer a1) { return 0; }
    public static int SDL_hid_set_nonblocking(long a0, boolean a1) { return 0; }
    public static int SDL_hid_write(long a0, java.nio.ByteBuffer a1) { return 0; }
}
