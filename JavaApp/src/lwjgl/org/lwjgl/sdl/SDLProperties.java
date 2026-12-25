package org.lwjgl.sdl;

import java.util.HashMap;
import java.util.Map;

/** Crystall: SDL's property sets (Cleanroom 0.7), a map each. */
public class SDLProperties {
    private static final Map<Integer, Map<String, Long>> SETS = new HashMap<>();
    private static int last = 0x1000;

    public static synchronized int SDL_CreateProperties() {
        SETS.put(++last, new HashMap<String, Long>());
        return last;
    }

    public static synchronized void SDL_DestroyProperties(int set) {
        SETS.remove(set);
    }

    public static synchronized boolean SDL_SetNumberProperty(int set, CharSequence name, long value) {
        Map<String, Long> values = SETS.get(set);
        if (values == null) return false;
        values.put(name.toString(), value);
        return true;
    }

    public static boolean SDL_SetBooleanProperty(int set, CharSequence name, boolean value) {
        return SDL_SetNumberProperty(set, name, value ? 1 : 0);
    }

    public static synchronized long SDL_GetNumberProperty(int set, CharSequence name, long otherwise) {
        Map<String, Long> values = SETS.get(set);
        Long value = values == null ? null : values.get(name.toString());
        return value == null ? otherwise : value;
    }

    public static long SDL_GetPointerProperty(int set, CharSequence name, long otherwise) {
        return SDL_GetNumberProperty(set, name, otherwise);
    }
}
