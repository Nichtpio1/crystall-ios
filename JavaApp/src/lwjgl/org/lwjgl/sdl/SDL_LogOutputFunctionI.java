package org.lwjgl.sdl;

/** SDL log callback; never called by the emulation (it has no native SDL logging). */
@FunctionalInterface
public interface SDL_LogOutputFunctionI {
    void invoke(long userdata, int category, int priority, long message);
}
