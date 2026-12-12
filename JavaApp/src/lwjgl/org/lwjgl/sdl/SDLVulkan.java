package org.lwjgl.sdl;

import java.nio.ByteBuffer;

import java.nio.LongBuffer;

import org.lwjgl.PointerBuffer;
import org.lwjgl.vulkan.VkAllocationCallbacks;
import org.lwjgl.vulkan.VkInstance;
import org.lwjgl.vulkan.VkPhysicalDevice;

/** Vulkan through SDL is not available on Crystall; Minecraft falls back to OpenGL. */
public final class SDLVulkan {
    private SDLVulkan() {}

    private static final String MESSAGE = "Vulkan is not supported on Crystall, use OpenGL";

    public static boolean SDL_Vulkan_LoadLibrary(CharSequence path) {
        return SDLShim.fail(MESSAGE);
    }

    public static void SDL_Vulkan_UnloadLibrary() {}

    public static long SDL_Vulkan_GetVkGetInstanceProcAddr() {
        SDLShim.fail(MESSAGE);
        return 0L;
    }

    public static PointerBuffer SDL_Vulkan_GetInstanceExtensions() {
        SDLShim.fail(MESSAGE);
        return null;
    }

    public static boolean SDL_Vulkan_CreateSurface(long window, VkInstance instance, VkAllocationCallbacks allocator, LongBuffer surface) {
        return SDLShim.fail(MESSAGE);
    }

    public static boolean SDL_Vulkan_GetPresentationSupport(VkInstance instance, VkPhysicalDevice physicalDevice, int queueFamilyIndex) {
        return false;
    }

    // The same functions taking NUL-terminated UTF-8 buffers, as LWJGL also offers them

    public static boolean SDL_Vulkan_LoadLibrary(ByteBuffer path) {
        return SDL_Vulkan_LoadLibrary(SDLShim.text(path));
    }
}
