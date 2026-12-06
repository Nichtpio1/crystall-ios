package org.lwjgl.sdl;

import org.lwjgl.glfw.GLFW;

public final class SDLInit {
    private SDLInit() {}

    public static boolean SDL_Init(int flags) {
        GLFW.glfwInit();
        return true;
    }

    public static boolean SDL_InitSubSystem(int flags) {
        return SDL_Init(flags);
    }

    public static void SDL_QuitSubSystem(int flags) {}

    public static void SDL_Quit() {
        // The iOS app keeps its surface; the JVM exit tears everything down.
    }

    public static boolean SDL_SetAppMetadata(CharSequence name, CharSequence version, CharSequence identifier) {
        return true;
    }

    public static boolean SDL_SetAppMetadataProperty(CharSequence name, CharSequence value) {
        return true;
    }
}
