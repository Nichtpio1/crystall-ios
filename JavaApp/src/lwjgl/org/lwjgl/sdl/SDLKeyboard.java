package org.lwjgl.sdl;

import java.nio.ByteBuffer;

public final class SDLKeyboard {
    private SDLKeyboard() {}

    public static ByteBuffer SDL_GetKeyboardState() {
        return SDLShim.keyboardState.duplicate();
    }

    public static short SDL_GetModState() {
        return SDLShim.modState;
    }

    public static void SDL_SetModState(short modstate) {
        SDLShim.modState = modstate;
    }

    public static int SDL_GetKeyFromScancode(int scancode, short modstate, boolean key_event) {
        return SDLKeys.keyFromScancode(scancode, modstate);
    }

    public static String SDL_GetKeyName(int key) {
        return SDLKeys.keyName(key);
    }

    public static String SDL_GetScancodeName(int scancode) {
        return SDLKeys.keyName(SDLKeys.keyFromScancode(scancode, 0));
    }

    public static boolean SDL_StartTextInput(long window) {
        SDLShim.textInput = true;
        return true;
    }

    public static boolean SDL_StopTextInput(long window) {
        SDLShim.textInput = false;
        return true;
    }

    public static boolean SDL_TextInputActive(long window) {
        return SDLShim.textInput;
    }

    public static boolean SDL_ClearComposition(long window) {
        return true;
    }

    public static boolean SDL_SetTextInputArea(long window, SDL_Rect.Buffer rect, int cursor) {
        return true;
    }

    public static boolean SDL_SetTextInputArea(long window, SDL_Rect rect, int cursor) {
        return true;
    }

    public static boolean SDL_HasScreenKeyboardSupport() {
        return true;
    }
}
