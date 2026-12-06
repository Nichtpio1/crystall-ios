package org.lwjgl.sdl;

import org.lwjgl.system.NativeResource;

public abstract class SDL_LogOutputFunction implements SDL_LogOutputFunctionI, NativeResource {

    protected SDL_LogOutputFunction() {}

    public static SDL_LogOutputFunction create(final SDL_LogOutputFunctionI instance) {
        if (instance instanceof SDL_LogOutputFunction) return (SDL_LogOutputFunction) instance;
        return new SDL_LogOutputFunction() {
            @Override
            public void invoke(long userdata, int category, int priority, long message) {
                instance.invoke(userdata, category, priority, message);
            }
        };
    }

    public long address() {
        return 0L;
    }

    @Override
    public void free() {}
}
