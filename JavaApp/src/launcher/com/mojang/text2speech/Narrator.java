package com.mojang.text2speech;

public interface Narrator {
    Narrator EMPTY = new NarratorDummy();

    void say(final String msg, final boolean interrupt);

    // Since Minecraft 1.21.5
    default void say(final String msg, final boolean interrupt, final float volume) {
        say(msg, interrupt);
    }

    void clear();

    boolean active();

    void destroy();

    static Narrator getNarrator() {
        return new NarratorDummy();
    }

    static void setJNAPath(String sep) {
        System.setProperty("jna.library.path", System.getProperty("jna.library.path") + sep + "./src/natives/resources/");
        System.setProperty("jna.library.path", System.getProperty("jna.library.path") + sep + System.getProperty("java.library.path"));
    }

    // Mods and newer versions name these when the narrator is switched on: without them the game closed at the start
    class InitializeException extends Exception {
        public InitializeException(final String msg, final Throwable cause) {
            super(msg, cause);
        }

        public InitializeException(final String msg) {
            super(msg);
        }
    }

    class FatalException extends RuntimeException {
        public FatalException(final String msg) {
            super(msg);
        }
    }
}
