package net.crystall.metal;

import mc.BackendCreationException;
import mc.GpuBackend;
import mc.GpuDebugOptions;
import mc.GpuDevice;
//#if 26.3
import mc.FrontendGpuDevice;
import org.jspecify.annotations.Nullable;
import org.lwjgl.sdl.SDLVideo;
//#else
import mc.ShaderSource;
import org.lwjgl.glfw.GLFW;
//#end

/** Takes the place of OpenGL and Vulkan in Minecraft's list of graphics backends (see MetalAgent). */
public final class MetalBackend implements GpuBackend {
    /** Only for the test on computers without Metal (test/dry) */
    static final boolean DRY = Boolean.getBoolean("crystall.metal.dry");

    @Override
    public String getName() {
        return "Metal";
    }

    private static String start(long surface) throws BackendCreationException {
        String name = CM.usable() ? CM.init(surface) : null;
        if (name == null) {
            throw new BackendCreationException("Metal did not start", BackendCreationException.Reason.OTHER);
        }
        CM.LOGGER.info("Drawing with Metal on {}", name);
        return name;
    }

    //#if 26.3
    @Override
    public void loadLibrary() throws BackendCreationException {
        if (!CM.usable()) {
            throw new BackendCreationException("Crystall Metal is not available", BackendCreationException.Reason.OTHER);
        }
    }

    @Override
    public void unloadLibrary() {
    }

    @Override
    public long createWindow(@Nullable String title, int width, int height, long flags) {
        return SDLVideo.SDL_CreateWindow(title, width, height, DRY ? flags : SDLVideo.SDL_WINDOW_METAL | flags);
    }

    //#if 26.4
    @Override
    public GpuDevice createDevice(String name, int version, GpuDebugOptions debug) throws BackendCreationException {
        return new FrontendGpuDevice(new MetalDevice(start(0), null), debug);
    }
    //#else
    @Override
    public GpuDevice createDevice(GpuDebugOptions debug) throws BackendCreationException {
        return new FrontendGpuDevice(new MetalDevice(start(0), null));
    }
    //#end
    //#else
    @Override
    public void setWindowHints() {
        GLFW.glfwWindowHint(GLFW.GLFW_CLIENT_API, GLFW.GLFW_NO_API);
    }

    @Override
    public void handleWindowCreationErrors(WINDOW_ERROR error) throws BackendCreationException {
        throw new BackendCreationException(error == null ? "The window could not be created" : error.toString(), BackendCreationException.Reason.GLFW_ERROR);
    }

    @Override
    public GpuDevice createDevice(long window, ShaderSource shaders, GpuDebugOptions debug, Runnable criticalShaders) throws BackendCreationException {
        return new GpuDevice(new MetalDevice(start(0), shaders), criticalShaders);
    }
    //#end
}
