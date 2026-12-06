package org.lwjgl.sdl;

import org.lwjgl.glfw.GLFW;
import org.lwjgl.system.SharedLibrary;

/** Crystall SDL3 emulation entry point (see {@link SDLShim}). */
public final class SDL {
    private SDL() {}

    /** There is no separate SDL library; the emulation lives in the app binary next to GLFW. */
    public static SharedLibrary getLibrary() {
        return GLFW.getLibrary();
    }
}
