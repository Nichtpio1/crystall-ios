package org.lwjgl.glfw;

import org.lwjgl.system.*;
import org.lwjgl.system.libffi.*;

import static org.lwjgl.system.APIUtil.*;
import static org.lwjgl.system.MemoryUtil.*;
import static org.lwjgl.system.libffi.LibFFI.*;

/** An input method was turned on or off. Minecraft 26.1 and 26.2 need it to start; it comes with LWJGL 3.4. */
@FunctionalInterface
public interface GLFWIMEStatusCallbackI extends CallbackI {
    FFICIF CIF = apiCreateCIF(FFI_DEFAULT_ABI, ffi_type_void, ffi_type_pointer);

    @Override
    default FFICIF getCallInterface() { return CIF; }

    @Override
    default void callback(long ret, long args) {
        invoke(memGetAddress(memGetAddress(args)));
    }

    void invoke(long window);
}
