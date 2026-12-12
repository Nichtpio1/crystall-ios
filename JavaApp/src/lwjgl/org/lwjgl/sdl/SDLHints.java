package org.lwjgl.sdl;

import java.nio.ByteBuffer;

import java.util.HashMap;
import java.util.Map;

public final class SDLHints {
    private SDLHints() {}

    private static final Map<String, String> HINTS = new HashMap<String, String>();

    public static boolean SDL_SetHint(CharSequence name, CharSequence value) {
        if (name == null) return false;
        synchronized (HINTS) {
            HINTS.put(name.toString(), value == null ? null : value.toString());
        }
        return true;
    }

    public static String SDL_GetHint(CharSequence name) {
        synchronized (HINTS) {
            return name == null ? null : HINTS.get(name.toString());
        }
    }

    // The same functions taking NUL-terminated UTF-8 buffers, as LWJGL also offers them

    public static boolean SDL_SetHint(ByteBuffer name, ByteBuffer value) {
        return SDL_SetHint(SDLShim.text(name), SDLShim.text(value));
    }

    public static String SDL_GetHint(ByteBuffer name) {
        return SDL_GetHint(SDLShim.text(name));
    }
}
