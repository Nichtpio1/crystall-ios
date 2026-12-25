package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDLFileSystem {
    public static java.lang.String SDL_GetBasePath() { return null; }
    public static java.lang.String SDL_GetCurrentDirectory() { return null; }
    public static boolean SDL_GetPathInfo(java.lang.CharSequence a0, SDL_PathInfo a1) { return false; }
    public static java.lang.String SDL_GetPrefPath(java.lang.CharSequence a0, java.lang.CharSequence a1) { return null; }
    public static java.lang.String SDL_GetUserFolder(int a0) { return null; }
    public static org.lwjgl.PointerBuffer SDL_GlobDirectory(java.lang.CharSequence a0, java.lang.CharSequence a1, int a2) { return null; }
}
