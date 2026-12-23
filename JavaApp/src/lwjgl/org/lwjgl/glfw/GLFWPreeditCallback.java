package org.lwjgl.glfw;

import org.lwjgl.system.*;

/** See {@link GLFWPreeditCallbackI}. */
public abstract class GLFWPreeditCallback extends Callback implements GLFWPreeditCallbackI {
    protected GLFWPreeditCallback() { super(CIF); }

    GLFWPreeditCallback(long functionPointer) { super(functionPointer); }

    public static GLFWPreeditCallback create(GLFWPreeditCallbackI instance) {
        return instance instanceof GLFWPreeditCallback ? (GLFWPreeditCallback) instance : new GLFWPreeditCallback() {
            @Override
            public void invoke(long window, int preedit_count, long preedit_string, int block_count, long block_sizes, int focused_block, int caret) { instance.invoke(window, preedit_count, preedit_string, block_count, block_sizes, focused_block, caret); }
        };
    }
}
