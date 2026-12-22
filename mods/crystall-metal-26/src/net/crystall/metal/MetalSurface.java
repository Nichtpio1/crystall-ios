package net.crystall.metal;

import java.util.Collection;
import java.util.List;
import mc.CommandEncoderBackend;
import mc.GpuSurface;
import mc.GpuSurfaceBackend;
import mc.GpuTextureView;
//#if 26.3
import org.lwjgl.sdl.SDLMetal;
//#else
import org.lwjgl.glfw.GLFWNativeCocoa;
//#end

final class MetalSurface implements GpuSurfaceBackend {
    private static final List<GpuSurface.PresentMode> MODES = List.of(GpuSurface.PresentMode.FIFO, GpuSurface.PresentMode.IMMEDIATE, GpuSurface.PresentMode.MAILBOX);
    //#if 26.3
    private final long view;
    //#end

    MetalSurface(long window) {
        //#if 26.3
        if (MetalBackend.DRY) {
            this.view = 0;
            return;
        }
        this.view = SDLMetal.SDL_Metal_CreateView(window);
        long layer = this.view == 0 ? 0 : SDLMetal.SDL_Metal_GetLayer(this.view);
        if (layer == 0) {
            throw new IllegalStateException("The window has no Metal layer");
        }
        CM.init(layer);
        //#else
        // In Crystall the window is the layer itself
        CM.init(CM.limit(2) == 1 ? window : GLFWNativeCocoa.glfwGetCocoaWindow(window));
        //#end
    }

    @Override
    public void configure(GpuSurface.Configuration config) {
        String mode = config.presentMode().name();
        CM.vsync(mode.startsWith("FIFO"));
    }

    //#if 26.4
    @Override
    public boolean isDXGI() {
        return false;
    }
    //#end

    @Override
    public boolean isSuboptimal() {
        return false;
    }

    /** The picture of the window is only taken at the very end, on the drawing thread. */
    @Override
    public void acquireNextTexture() {
    }

    @Override
    public void blitFromTexture(CommandEncoderBackend encoder, GpuTextureView texture) {
        Recorder.op(Recorder.PRESENT, 0, 8);
        Recorder.l(((MetalTextureView) texture).pointer);
    }

    @Override
    public void present() {
    }

    @Override
    public Collection<GpuSurface.PresentMode> supportedPresentModes() {
        return MODES;
    }

    @Override
    public void close() {
        Recorder.finish();
        //#if 26.3
        if (this.view != 0) {
            SDLMetal.SDL_Metal_DestroyView(this.view);
        }
        //#end
    }
}
