package org.lwjgl.sdl;

import java.nio.ByteBuffer;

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

    // The same functions taking NUL-terminated UTF-8 buffers, as LWJGL also offers them

    public static boolean SDL_SetAppMetadata(ByteBuffer name, ByteBuffer version, ByteBuffer identifier) {
        return SDL_SetAppMetadata(SDLShim.text(name), SDLShim.text(version), SDLShim.text(identifier));
    }

    public static boolean SDL_SetAppMetadataProperty(ByteBuffer name, ByteBuffer value) {
        return SDL_SetAppMetadataProperty(SDLShim.text(name), SDLShim.text(value));
    }

    /**
     * Whether windows and events may be used on this thread. The GLFW bridge allows it on every thread. Cleanroom 0.7
     * reads no events at all on Apple systems while this is false.
     */
    public static boolean SDL_IsMainThread() {
        return true;
    }
}
