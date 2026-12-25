package org.lwjgl.sdl;

/** Crystall: the SDL version the emulation says it is. */
public class SDLVersion {
    public static int SDL_GetVersion() { return 3004000; }
    public static String SDL_GetRevision() { return "Crystall"; }
    public static int SDL_VERSIONNUM_MAJOR(int version) { return version / 1000000; }
    public static int SDL_VERSIONNUM_MINOR(int version) { return version / 1000 % 1000; }
    public static int SDL_VERSIONNUM_MICRO(int version) { return version % 1000; }
}
