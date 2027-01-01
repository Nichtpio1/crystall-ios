package com.mojang.text2speech;

public class NarratorDummy implements Narrator {
    @Override
    public void say(final String msg, final boolean interrupt) {
    }

    @Override
    public void clear() {
    }

    @Override
    public boolean active() {
        // "No" makes the game ask with a window of the desktop, which iOS does not have
        return true;
    }

    @Override
    public void destroy() {

    }
}
