package org.lwjgl.sdl;

import java.nio.ByteBuffer;

import java.nio.charset.StandardCharsets;

import org.lwjgl.glfw.CallbackBridge;

public final class SDLClipboard {
    private SDLClipboard() {}

    public static String SDL_GetClipboardText() {
        try {
            String text = CallbackBridge.nativeClipboard(CallbackBridge.CLIPBOARD_PASTE, null);
            return text == null ? "" : text;
        } catch (Throwable t) {
            return "";
        }
    }

    public static boolean SDL_SetClipboardText(CharSequence text) {
        try {
            byte[] bytes = (text == null ? "" : text.toString()).getBytes(StandardCharsets.UTF_8);
            CallbackBridge.nativeClipboard(CallbackBridge.CLIPBOARD_COPY, bytes);
            return true;
        } catch (Throwable t) {
            return SDLShim.fail("Clipboard is not available: " + t);
        }
    }

    public static boolean SDL_HasClipboardText() {
        return !SDL_GetClipboardText().isEmpty();
    }

    // The same functions taking NUL-terminated UTF-8 buffers, as LWJGL also offers them

    public static boolean SDL_SetClipboardText(ByteBuffer text) {
        return SDL_SetClipboardText(SDLShim.text(text));
    }

    // Cleanroom 0.7 asks for these; they do nothing
    public static boolean SDL_ClearClipboardData() { return true; }
    public static java.nio.ByteBuffer SDL_GetClipboardData(java.lang.CharSequence a0) { return null; }
    public static java.lang.String SDL_GetPrimarySelectionText() { return null; }
    public static boolean SDL_HasClipboardData(java.lang.CharSequence a0) { return false; }
    public static boolean SDL_HasPrimarySelectionText() { return false; }
    public static boolean SDL_SetClipboardData(SDL_ClipboardDataCallbackI a0, SDL_ClipboardCleanupCallbackI a1, long a2, org.lwjgl.PointerBuffer a3) { return true; }
    public static boolean SDL_SetPrimarySelectionText(java.lang.CharSequence a0) { return true; }
}
