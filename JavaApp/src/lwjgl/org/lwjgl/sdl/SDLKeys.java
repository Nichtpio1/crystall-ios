package org.lwjgl.sdl;

/** Key code tables for the SDL3 emulation (US layout, like SDL's default keymap). */
final class SDLKeys {

    private SDLKeys() {}

    static final int SCANCODE_COUNT = 512;
    static final int SCANCODE_CAPSLOCK = 57;
    static final int SCANCODE_MASK = 1 << 30;

    static final int KMOD_LSHIFT = 0x0001, KMOD_RSHIFT = 0x0002;
    static final int KMOD_LCTRL = 0x0040, KMOD_RCTRL = 0x0080;
    static final int KMOD_LALT = 0x0100, KMOD_RALT = 0x0200;
    static final int KMOD_LGUI = 0x0400, KMOD_RGUI = 0x0800;
    static final int KMOD_CAPS = 0x2000;

    private static final int[] GLFW_TO_SCANCODE = new int[349];
    private static final int[] SCANCODE_TO_KEY = new int[SCANCODE_COUNT];
    private static final String[] SCANCODE_NAME = new String[SCANCODE_COUNT];

    private static void map(int glfwKey, int scancode, int key, String name) {
        if (glfwKey >= 0) GLFW_TO_SCANCODE[glfwKey] = scancode;
        SCANCODE_TO_KEY[scancode] = key;
        SCANCODE_NAME[scancode] = name;
    }

    private static void special(int glfwKey, int scancode, String name) {
        map(glfwKey, scancode, scancode | SCANCODE_MASK, name);
    }

    static {
        // Letters: GLFW 65..90, scancode 4..29, keycode 'a'..'z'
        for (int i = 0; i < 26; i++) {
            map(65 + i, 4 + i, 'a' + i, String.valueOf((char) ('A' + i)));
        }
        // Digits: GLFW '1'..'9' -> scancode 30..38, '0' -> 39
        for (int i = 1; i <= 9; i++) {
            map(48 + i, 29 + i, '0' + i, String.valueOf((char) ('0' + i)));
        }
        map(48, 39, '0', "0");

        map(257, 40, '\r', "Return");
        map(256, 41, 0x1B, "Escape");
        map(259, 42, '\b', "Backspace");
        map(258, 43, '\t', "Tab");
        map(32, 44, ' ', "Space");
        map(45, 45, '-', "-");
        map(61, 46, '=', "=");
        map(91, 47, '[', "[");
        map(93, 48, ']', "]");
        map(92, 49, '\\', "\\");
        map(59, 51, ';', ";");
        map(39, 52, '\'', "'");
        map(96, 53, '`', "`");
        map(44, 54, ',', ",");
        map(46, 55, '.', ".");
        map(47, 56, '/', "/");
        special(280, 57, "CapsLock");
        for (int i = 0; i < 12; i++) {
            special(290 + i, 58 + i, "F" + (i + 1));           // F1..F12
        }
        special(283, 70, "PrintScreen");
        special(281, 71, "ScrollLock");
        special(284, 72, "Pause");
        special(260, 73, "Insert");
        special(268, 74, "Home");
        special(266, 75, "PageUp");
        map(261, 76, 0x7F, "Delete");
        special(269, 77, "End");
        special(267, 78, "PageDown");
        special(262, 79, "Right");
        special(263, 80, "Left");
        special(264, 81, "Down");
        special(265, 82, "Up");
        special(282, 83, "Numlock");
        special(331, 84, "Keypad /");
        special(332, 85, "Keypad *");
        special(333, 86, "Keypad -");
        special(334, 87, "Keypad +");
        special(335, 88, "Keypad Enter");
        for (int i = 1; i <= 9; i++) {
            special(320 + i, 88 + i, "Keypad " + i);           // KP_1..KP_9 = 89..97
        }
        special(320, 98, "Keypad 0");
        special(330, 99, "Keypad .");
        special(161, 100, "\\");                              // WORLD_1 -> NONUSBACKSLASH
        special(336, 103, "Keypad =");
        for (int i = 0; i < 12; i++) {
            special(302 + i, 104 + i, "F" + (13 + i));         // F13..F24
        }
        special(348, 118, "Menu");
        special(341, 224, "Left Ctrl");
        special(340, 225, "Left Shift");
        special(342, 226, "Left Alt");
        special(343, 227, "Left GUI");
        special(345, 228, "Right Ctrl");
        special(344, 229, "Right Shift");
        special(346, 230, "Right Alt");
        special(347, 231, "Right GUI");
    }

    static int scancodeFromGlfw(int glfwKey) {
        if (glfwKey < 0 || glfwKey >= GLFW_TO_SCANCODE.length) return 0;
        return GLFW_TO_SCANCODE[glfwKey];
    }

    static int keyFromScancode(int scancode, int mods) {
        if (scancode <= 0 || scancode >= SCANCODE_COUNT) return 0;
        int key = SCANCODE_TO_KEY[scancode];
        return key != 0 ? key : (scancode | SCANCODE_MASK);
    }

    static String keyName(int key) {
        if (key == 0) return "";
        if ((key & SCANCODE_MASK) != 0) {
            int scancode = key & ~SCANCODE_MASK;
            if (scancode > 0 && scancode < SCANCODE_COUNT && SCANCODE_NAME[scancode] != null) {
                return SCANCODE_NAME[scancode];
            }
            return "";
        }
        switch (key) {
            case '\r': return "Return";
            case 0x1B: return "Escape";
            case '\b': return "Backspace";
            case '\t': return "Tab";
            case ' ': return "Space";
            case 0x7F: return "Delete";
            default:
                if (key >= 'a' && key <= 'z') return String.valueOf((char) (key - 32));
                if (key < 0x110000 && key > 0x20) return new String(Character.toChars(key));
                return "";
        }
    }

    static int modifierBit(int scancode) {
        switch (scancode) {
            case 224: return KMOD_LCTRL;
            case 225: return KMOD_LSHIFT;
            case 226: return KMOD_LALT;
            case 227: return KMOD_LGUI;
            case 228: return KMOD_RCTRL;
            case 229: return KMOD_RSHIFT;
            case 230: return KMOD_RALT;
            case 231: return KMOD_RGUI;
            default: return 0;
        }
    }
}
