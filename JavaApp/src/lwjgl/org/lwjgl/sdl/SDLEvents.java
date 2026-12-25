package org.lwjgl.sdl;

import static org.lwjgl.system.MemoryUtil.*;

public final class SDLEvents {
    private SDLEvents() {}

    public static void SDL_PumpEvents() {
        SDLShim.pump();
    }

    public static boolean SDL_PollEvent(SDL_Event event) {
        if (SDLShim.isEmpty()) {
            SDLShim.pump();
        }
        SDLShim.Ev ev = SDLShim.poll();
        if (ev == null) return false;
        if (event != null) write(ev, event.address());
        return true;
    }

    public static boolean SDL_HasEvent(int type) {
        return SDL_HasEvents(type, type);
    }

    public static boolean SDL_HasEvents(int minType, int maxType) {
        // Rarely used by Minecraft; a cheap approximation is enough.
        return !SDLShim.isEmpty();
    }

    public static void SDL_FlushEvent(int type) {
        SDLShim.flush(type, type);
    }

    public static void SDL_FlushEvents(int minType, int maxType) {
        SDLShim.flush(minType, maxType);
    }

    public static long SDL_GetWindowFromEvent(SDL_Event event) {
        return SDLShim.window;
    }

    private static void write(SDLShim.Ev ev, long a) {
        memSet(a, 0, SDL_Event.SIZEOF);
        memPutInt(a, ev.type);
        memPutLong(a + 8, SDLShim.nanos());
        memPutInt(a + 16, SDLShim.WINDOW_ID); // windowID / displayID, both 1
        switch (ev.type) {
            case SDLShim.EVENT_KEY_DOWN:
            case SDLShim.EVENT_KEY_UP:
                memPutInt(a + SDL_KeyboardEvent.SCANCODE, ev.i1);
                memPutInt(a + SDL_KeyboardEvent.KEY, ev.i2);
                memPutShort(a + SDL_KeyboardEvent.MOD, (short) ev.i3);
                memPutShort(a + SDL_KeyboardEvent.RAW, (short) ev.i1);
                memPutByte(a + SDL_KeyboardEvent.DOWN, (byte) (ev.type == SDLShim.EVENT_KEY_DOWN ? 1 : 0));
                memPutByte(a + SDL_KeyboardEvent.REPEAT, (byte) (ev.flag ? 1 : 0));
                break;
            case SDLShim.EVENT_TEXT_INPUT:
                memPutAddress(a + SDL_TextInputEvent.TEXT, SDLShim.nativeString(ev.text));
                break;
            case SDLShim.EVENT_MOUSE_MOTION:
                memPutInt(a + SDL_MouseMotionEvent.STATE, SDLShim.mouseButtons);
                memPutFloat(a + SDL_MouseMotionEvent.X, ev.f1);
                memPutFloat(a + SDL_MouseMotionEvent.Y, ev.f2);
                memPutFloat(a + SDL_MouseMotionEvent.XREL, ev.f3);
                memPutFloat(a + SDL_MouseMotionEvent.YREL, ev.f4);
                break;
            case SDLShim.EVENT_MOUSE_BUTTON_DOWN:
            case SDLShim.EVENT_MOUSE_BUTTON_UP:
                memPutByte(a + SDL_MouseButtonEvent.BUTTON, (byte) ev.i1);
                memPutByte(a + SDL_MouseButtonEvent.DOWN, (byte) (ev.flag ? 1 : 0));
                memPutByte(a + SDL_MouseButtonEvent.CLICKS, (byte) 1);
                memPutFloat(a + SDL_MouseButtonEvent.X, ev.f1);
                memPutFloat(a + SDL_MouseButtonEvent.Y, ev.f2);
                break;
            case SDLShim.EVENT_MOUSE_WHEEL:
                memPutFloat(a + SDL_MouseWheelEvent.X, ev.f1);
                memPutFloat(a + SDL_MouseWheelEvent.Y, ev.f2);
                memPutFloat(a + SDL_MouseWheelEvent.MOUSE_X, ev.f3);
                memPutFloat(a + SDL_MouseWheelEvent.MOUSE_Y, ev.f4);
                memPutInt(a + SDL_MouseWheelEvent.INTEGER_X, (int) ev.f1);
                memPutInt(a + SDL_MouseWheelEvent.INTEGER_Y, (int) ev.f2);
                break;
            default:
                // window / display events: data1, data2
                memPutInt(a + SDL_WindowEvent.DATA1, ev.i1);
                memPutInt(a + SDL_WindowEvent.DATA2, ev.i2);
                break;
        }
    }
}
