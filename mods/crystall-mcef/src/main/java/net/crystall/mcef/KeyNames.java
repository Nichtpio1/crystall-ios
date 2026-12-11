package net.crystall.mcef;

/** GLFW key numbers to the names web pages see in KeyboardEvent (key, code, keyCode). */
final class KeyNames {
    record Key(String key, String code, int keyCode) {
    }

    private KeyNames() {
    }

    static Key of(int glfw, int mods) {
        boolean shift = (mods & 1) != 0;
        if (glfw >= 65 && glfw <= 90) { // A-Z
            char c = (char) glfw;
            return new Key(String.valueOf(shift ? c : Character.toLowerCase(c)), "Key" + c, glfw);
        }
        if (glfw >= 48 && glfw <= 57) { // 0-9
            return new Key(String.valueOf((char) glfw), "Digit" + (char) glfw, glfw);
        }
        if (glfw >= 290 && glfw <= 314) { // F1-F25
            int n = glfw - 289;
            return new Key("F" + n, "F" + n, 111 + n);
        }
        if (glfw >= 320 && glfw <= 329) { // keypad 0-9
            int n = glfw - 320;
            return new Key(String.valueOf(n), "Numpad" + n, 96 + n);
        }
        return switch (glfw) {
            case 32 -> new Key(" ", "Space", 32);
            case 39 -> new Key("'", "Quote", 222);
            case 44 -> new Key(",", "Comma", 188);
            case 45 -> new Key("-", "Minus", 189);
            case 46 -> new Key(".", "Period", 190);
            case 47 -> new Key("/", "Slash", 191);
            case 59 -> new Key(";", "Semicolon", 186);
            case 61 -> new Key("=", "Equal", 187);
            case 91 -> new Key("[", "BracketLeft", 219);
            case 92 -> new Key("\\", "Backslash", 220);
            case 93 -> new Key("]", "BracketRight", 221);
            case 96 -> new Key("`", "Backquote", 192);
            case 256 -> new Key("Escape", "Escape", 27);
            case 257 -> new Key("Enter", "Enter", 13);
            case 258 -> new Key("Tab", "Tab", 9);
            case 259 -> new Key("Backspace", "Backspace", 8);
            case 260 -> new Key("Insert", "Insert", 45);
            case 261 -> new Key("Delete", "Delete", 46);
            case 262 -> new Key("ArrowRight", "ArrowRight", 39);
            case 263 -> new Key("ArrowLeft", "ArrowLeft", 37);
            case 264 -> new Key("ArrowDown", "ArrowDown", 40);
            case 265 -> new Key("ArrowUp", "ArrowUp", 38);
            case 266 -> new Key("PageUp", "PageUp", 33);
            case 267 -> new Key("PageDown", "PageDown", 34);
            case 268 -> new Key("Home", "Home", 36);
            case 269 -> new Key("End", "End", 35);
            case 280 -> new Key("CapsLock", "CapsLock", 20);
            case 284 -> new Key("Pause", "Pause", 19);
            case 330 -> new Key(".", "NumpadDecimal", 110);
            case 331 -> new Key("/", "NumpadDivide", 111);
            case 332 -> new Key("*", "NumpadMultiply", 106);
            case 333 -> new Key("-", "NumpadSubtract", 109);
            case 334 -> new Key("+", "NumpadAdd", 107);
            case 335 -> new Key("Enter", "NumpadEnter", 13);
            case 340 -> new Key("Shift", "ShiftLeft", 16);
            case 341 -> new Key("Control", "ControlLeft", 17);
            case 342 -> new Key("Alt", "AltLeft", 18);
            case 343 -> new Key("Meta", "MetaLeft", 91);
            case 344 -> new Key("Shift", "ShiftRight", 16);
            case 345 -> new Key("Control", "ControlRight", 17);
            case 346 -> new Key("Alt", "AltRight", 18);
            case 347 -> new Key("Meta", "MetaRight", 92);
            default -> new Key("Unidentified", "", 0);
        };
    }
}
