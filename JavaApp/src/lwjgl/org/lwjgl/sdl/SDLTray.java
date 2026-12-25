package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDLTray {
    public static long SDL_CreateTrayMenu(long a0) { return 0; }
    public static long SDL_CreateTraySubmenu(long a0) { return 0; }
    public static void SDL_DestroyTray(long a0) {  }
    public static boolean SDL_GetTrayEntryChecked(long a0) { return false; }
    public static long SDL_GetTrayMenu(long a0) { return 0; }
    public static long SDL_InsertTrayEntryAt(long a0, int a1, java.lang.CharSequence a2, int a3) { return 0; }
    public static void SDL_SetTrayEntryCallback(long a0, SDL_TrayCallbackI a1, long a2) {  }
    public static void SDL_SetTrayIcon(long a0, SDL_Surface a1) {  }
    public static void SDL_SetTrayTooltip(long a0, java.lang.CharSequence a1) {  }
    public static void SDL_UpdateTrays() {  }
    public static long nSDL_CreateTray(long a0, long a1) { return 0; }
    public static long nSDL_InsertTrayEntryAt(long a0, int a1, long a2, int a3) { return 0; }
}
