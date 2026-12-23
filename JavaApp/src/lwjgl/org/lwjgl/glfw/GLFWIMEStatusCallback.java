package org.lwjgl.glfw;

import org.lwjgl.system.*;

/** See {@link GLFWIMEStatusCallbackI}. */
public abstract class GLFWIMEStatusCallback extends Callback implements GLFWIMEStatusCallbackI {
    protected GLFWIMEStatusCallback() { super(CIF); }

    GLFWIMEStatusCallback(long functionPointer) { super(functionPointer); }

    public static GLFWIMEStatusCallback create(GLFWIMEStatusCallbackI instance) {
        return instance instanceof GLFWIMEStatusCallback ? (GLFWIMEStatusCallback) instance : new GLFWIMEStatusCallback() {
            @Override
            public void invoke(long window) { instance.invoke(window); }
        };
    }
}
