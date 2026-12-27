package net.crystall.metal;

import com.mojang.blaze3d.buffers.GpuBuffer;
import com.mojang.blaze3d.pipeline.CompiledRenderPipeline;
import com.mojang.blaze3d.pipeline.RenderPipeline;
import com.mojang.blaze3d.systems.CommandEncoder;
import com.mojang.blaze3d.systems.RenderSystem;
import com.mojang.blaze3d.systems.GpuDevice;
import com.mojang.blaze3d.textures.AddressMode;
import com.mojang.blaze3d.textures.FilterMode;
import com.mojang.blaze3d.textures.GpuTexture;
import com.mojang.blaze3d.textures.GpuTextureView;
import com.mojang.blaze3d.textures.TextureFormat;
import java.nio.ByteBuffer;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Map;
import java.util.OptionalDouble;
import java.util.function.Supplier;
import net.minecraft.client.gl.GpuSampler;
import net.minecraft.client.gl.ShaderSourceGetter;
import org.jspecify.annotations.Nullable;
import org.lwjgl.glfw.GLFWNativeCocoa;
import org.lwjgl.system.MemoryUtil;

/** Minecraft's graphics device, drawn by Metal instead of OpenGL. */
public final class MetalDevice implements GpuDevice {
    final int uniformAlignment = CM.limit(1);
    private final int maxTextureSize = CM.limit(0);
    private final String name;
    private final ShaderSourceGetter sources;
    private final MetalEncoder encoder = new MetalEncoder(this);
    private final Map<RenderPipeline, MetalPipeline> pipelines = new IdentityHashMap<>();

    private MetalDevice(String name, ShaderSourceGetter sources) {
        this.name = name;
        this.sources = sources;
    }

    /** Null when Metal cannot be used here. */
    public static @Nullable MetalDevice create(long window, ShaderSourceGetter sources) {
        String name = CM.init(CM.limit(2) == 1 ? window : GLFWNativeCocoa.glfwGetCocoaWindow(window));
        if (name == null) {
            CM.LOGGER.error("{} did not start", CM.API);
            return null;
        }
        CM.LOGGER.info("Drawing with {} on {}", CM.API, name);
        return new MetalDevice(name, sources);
    }

    /** Minecraft swaps the window's buffers here. */
    public static void endFrame() {
        Recorder.endFrame();
    }

    /** How long the graphics chip took for the newest finished picture; 0 when nobody knows (OpenGL) */
    public static double gpuMillis() {
        return RenderSystem.getDevice() instanceof MetalDevice ? CM.gpuTime() / 1e6 : 0;
    }

    /** Draws one picture into a larger one. false when this device leaves it to the caller */
    public boolean upscale(GpuTextureView from, GpuTextureView to) {
        if (CM.VULKAN) {
            return false;
        }
        Recorder.op(Recorder.UPSCALE, 0, 16);
        Recorder.l(((MetalTextureView) from).pointer);
        Recorder.l(((MetalTextureView) to).pointer);
        return true;
    }

    public static void setVsync(boolean on) {
        CM.vsync(on);
    }

    /** Before the window goes away. */
    public static void finish() {
        Recorder.finish();
    }

    MetalPipeline pipeline(RenderPipeline pipeline) {
        MetalPipeline p = this.pipelines.get(pipeline);
        if (p == null) {
            p = MetalPipeline.create(pipeline, this.sources);
            this.pipelines.put(pipeline, p);
        }
        return p;
    }

    String @Nullable [] sources(RenderPipeline pipeline) {
        return MetalPipeline.sources(pipeline, this.sources);
    }

    @Override
    public CommandEncoder createCommandEncoder() {
        return this.encoder;
    }

    @Override
    public GpuSampler createSampler(AddressMode u, AddressMode v, FilterMode min, FilterMode mag, int maxAnisotropy, OptionalDouble maxLod) {
        if (maxAnisotropy < 1 || maxAnisotropy > 16) {
            throw new IllegalArgumentException("maxAnisotropy out of range; must be >= 1 and <= 16, but was " + maxAnisotropy);
        }
        return new MetalSampler(u, v, min, mag, maxAnisotropy, maxLod);
    }

    @Override
    public GpuTexture createTexture(@Nullable Supplier<String> label, int usage, TextureFormat format, int width, int height, int layers, int mips) {
        return this.createTexture(label == null ? null : label.get(), usage, format, width, height, layers, mips);
    }

    @Override
    public GpuTexture createTexture(@Nullable String label, int usage, TextureFormat format, int width, int height, int layers, int mips) {
        if (mips < 1 || layers < 1) {
            throw new IllegalArgumentException("mipLevels and depthOrLayers must be at least 1");
        }
        boolean cube = (usage & GpuTexture.USAGE_CUBEMAP_COMPATIBLE) != 0;
        if (cube && (width != height || layers != 6)) {
            throw new IllegalArgumentException("Cubemap textures must be square with 6 layers, but got " + width + "x" + height + "x" + layers);
        }
        if (!cube && layers > 1) {
            throw new UnsupportedOperationException("Array or 3D textures are not yet supported");
        }
        return new MetalTexture(usage, label == null ? "texture" : label, format, width, height, layers, mips);
    }

    @Override
    public GpuTextureView createTextureView(GpuTexture texture) {
        return this.createTextureView(texture, 0, texture.getMipLevels());
    }

    @Override
    public GpuTextureView createTextureView(GpuTexture texture, int base, int levels) {
        if (texture.isClosed()) {
            throw new IllegalArgumentException("Can't create texture view with closed texture");
        }
        if (base < 0 || base + levels > texture.getMipLevels()) {
            throw new IllegalArgumentException(levels + " mip levels starting from " + base + " are out of range for " + texture.getMipLevels() + " mip levels");
        }
        return new MetalTextureView((MetalTexture) texture, base, levels);
    }

    @Override
    public GpuBuffer createBuffer(@Nullable Supplier<String> label, int usage, long size) {
        if (size <= 0) {
            throw new IllegalArgumentException("Buffer size must be greater than zero");
        }
        return new MetalBuffer(usage, size);
    }

    @Override
    public GpuBuffer createBuffer(@Nullable Supplier<String> label, int usage, ByteBuffer data) {
        if (!data.hasRemaining()) {
            throw new IllegalArgumentException("Buffer source must not be empty");
        }
        MetalBuffer b = new MetalBuffer(usage, data.remaining());
        MemoryUtil.memCopy(MemoryUtil.memAddress(data), CM.contents(b.pointer), data.remaining());
        return b;
    }

    @Override
    public String getImplementationInformation() {
        return this.name + ", " + CM.API + " (Crystall)";
    }

    @Override
    public List<String> getLastDebugMessages() {
        return List.of();
    }

    @Override
    public boolean isDebuggingEnabled() {
        return false;
    }

    @Override
    public String getVendor() {
        return CM.VULKAN ? "Crystall" : "Apple";
    }

    @Override
    public String getBackendName() {
        return CM.API;
    }

    @Override
    public String getVersion() {
        return "Crystall " + CM.API;
    }

    @Override
    public String getRenderer() {
        return this.name;
    }

    @Override
    public int getMaxTextureSize() {
        return this.maxTextureSize;
    }

    @Override
    public int getUniformOffsetAlignment() {
        return this.uniformAlignment;
    }

    @Override
    public CompiledRenderPipeline precompilePipeline(RenderPipeline pipeline, @Nullable ShaderSourceGetter sources) {
        MetalPipeline p = this.pipelines.get(pipeline);
        if (p == null) {
            p = MetalPipeline.create(pipeline, sources == null ? this.sources : sources);
            this.pipelines.put(pipeline, p);
        }
        return p;
    }

    @Override
    public void clearPipelineCache() {
        for (MetalPipeline p : this.pipelines.values()) {
            if (p.isValid()) {
                Recorder.delete(Recorder.PIPELINE_KIND, p.pointer());
            }
        }
        this.pipelines.clear();
    }

    @Override
    public List<String> getEnabledExtensions() {
        return List.of();
    }

    @Override
    public int getMaxSupportedAnisotropy() {
        return 16;
    }

    @Override
    public void close() {
        this.clearPipelineCache();
        Recorder.finish();
    }
}
