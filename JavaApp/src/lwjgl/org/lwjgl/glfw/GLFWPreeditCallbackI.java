package org.lwjgl.glfw;

import org.lwjgl.system.*;
import org.lwjgl.system.libffi.*;

import static org.lwjgl.system.APIUtil.*;
import static org.lwjgl.system.MemoryUtil.*;
import static org.lwjgl.system.libffi.LibFFI.*;

/** Text that an input method is still composing. Minecraft 26.1 and 26.2 need it to start; it comes with LWJGL 3.4. */
@FunctionalInterface
public interface GLFWPreeditCallbackI extends CallbackI {
    FFICIF CIF = apiCreateCIF(FFI_DEFAULT_ABI, ffi_type_void, ffi_type_pointer, ffi_type_sint32, ffi_type_pointer, ffi_type_sint32, ffi_type_pointer, ffi_type_sint32, ffi_type_sint32);

    @Override
    default FFICIF getCallInterface() { return CIF; }

    @Override
    default void callback(long ret, long args) {
        invoke(memGetAddress(memGetAddress(args)),
            memGetInt(memGetAddress(args + 1L * POINTER_SIZE)),
            memGetAddress(memGetAddress(args + 2L * POINTER_SIZE)),
            memGetInt(memGetAddress(args + 3L * POINTER_SIZE)),
            memGetAddress(memGetAddress(args + 4L * POINTER_SIZE)),
            memGetInt(memGetAddress(args + 5L * POINTER_SIZE)),
            memGetInt(memGetAddress(args + 6L * POINTER_SIZE)));
    }

    void invoke(long window, int preedit_count, long preedit_string, int block_count, long block_sizes, int focused_block, int caret);
}
