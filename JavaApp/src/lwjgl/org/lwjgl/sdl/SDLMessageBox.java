package org.lwjgl.sdl;

import java.nio.IntBuffer;

public final class SDLMessageBox {
    private SDLMessageBox() {}

    public static boolean SDL_ShowMessageBox(SDL_MessageBoxData data, IntBuffer buttonid) {
        System.err.println("[SDL MessageBox] " + data.titleString() + ": " + data.messageString());
        return SDLShim.fail("Message boxes are not supported on Crystall");
    }

    public static boolean SDL_ShowSimpleMessageBox(int flags, CharSequence title, CharSequence message, long window) {
        System.err.println("[SDL MessageBox] " + title + ": " + message);
        return SDLShim.fail("Message boxes are not supported on Crystall");
    }
}
