package net.crystall.metal;

import java.nio.ByteBuffer;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Map;
import java.util.OptionalDouble;
import java.util.Set;
import java.util.function.BooleanSupplier;
import java.util.function.Supplier;
import mc.AddressMode;
import mc.CommandEncoderBackend;
import mc.DeviceFeatures;
import mc.DeviceInfo;
import mc.DeviceLimits;
import mc.DeviceType;
import mc.FilterMode;
import mc.GpuBuffer;
import mc.GpuDeviceBackend;
import mc.GpuFormat;
import mc.GpuQueryPool;
import mc.GpuSampler;
import mc.GpuSurfaceBackend;
import mc.GpuTexture;
import mc.GpuTextureView;
import mc.HintsAndWorkarounds;
import mc.ShaderSource;
import org.jspecify.annotations.Nullable;
import org.lwjgl.system.MemoryUtil;
//#if 26.3
import mc.BackendRenderPipeline;
//#if 26.4
import mc.CompiledRenderPipeline;
//#end
//#else
import mc.CompiledRenderPipeline;
import mc.RenderPipeline;
//#end

/** Minecraft's graphics device, drawn by Metal. */
final class MetalDevice implements GpuDeviceBackend {
    private final DeviceInfo info;
    private final MetalEncoder encoder = new MetalEncoder(this);
    //#if 26.2
    private final ShaderSource shaders;
    private final Map<RenderPipeline, MetalPipeline> pipelines = new IdentityHashMap<>();
    static MetalDevice current;
    //#end

    MetalDevice(String name, @Nullable ShaderSource shaders) {
        //#if 26.2
        this.shaders = shaders;
        current = this;
        //#end
        int most = Integer.MAX_VALUE;
        this.info = new DeviceInfo(
            name, "Apple", "Crystall Metal", true, "Metal", 1,
            //#if 26.3
            new DeviceLimits(16, CM.limit(1), CM.limit(0), 1L << 30, most, 8, most),
            //#if 26.4
            new DeviceFeatures(false, true, false, true, true, true, true, true, true),
            //#else
            new DeviceFeatures(true, false, true, true, true, true, true, true),
            //#end
            Set.of(), new HintsAndWorkarounds(false, false, false, false), DeviceType.INTEGRATED
            //#else
            new DeviceLimits(16, CM.limit(1), CM.limit(0), 1L << 30, most, 8),
            new DeviceFeatures(false, true, true, true, true, true, true),
            Set.of(), new HintsAndWorkarounds(false, false), DeviceType.INTEGRATED
            //#end
        );
    }

    //#if 26.3
    //#if 26.4
    @Override
    public GpuSurfaceBackend createSurface(long window, BooleanSupplier hidden, boolean dxgi) {
        return new MetalSurface(window);
    }

    @Override
    public BackendRenderPipeline.Pending compilePipeline(CompiledRenderPipeline.CreateInfo info) {
    //#else
    @Override
    public GpuSurfaceBackend createSurface(long window, BooleanSupplier hidden) {
        return new MetalSurface(window);
    }

    @Override
    public BackendRenderPipeline.Pending compilePipeline(BackendRenderPipeline.CreateInfo info) {
    //#end
        // The shaders are copied now, the native side compiles them on other threads
        MetalPipeline p = MetalPipeline.create(info);
        return () -> p;
    }

    @Override
    public long getTimestampCalibrationOffset() {
        return 0;
    }
    //#else
    @Override
    public GpuSurfaceBackend createSurface(long window) {
        return new MetalSurface(window);
    }

    @Override
    public GpuTexture createTexture(@Nullable Supplier<String> label, int usage, GpuFormat format, int width, int height, int layers, int mips) {
        return this.createTexture(label == null ? null : label.get(), usage, format, width, height, layers, mips);
    }

    @Override
    public GpuTextureView createTextureView(GpuTexture texture) {
        return this.createTextureView(texture, 0, texture.getMipLevels());
    }

    MetalPipeline pipeline(RenderPipeline pipeline) {
        return (MetalPipeline) this.precompilePipeline(pipeline, null);
    }

    @Override
    public CompiledRenderPipeline precompilePipeline(RenderPipeline pipeline, @Nullable ShaderSource shaders) {
        MetalPipeline p = this.pipelines.get(pipeline);
        if (p == null) {
            p = MetalPipeline.create(pipeline, shaders == null ? this.shaders : shaders);
            this.pipelines.put(pipeline, p);
        }
        return p;
    }

    @Override
    public void clearPipelineCache() {
        this.pipelines.values().forEach(MetalPipeline::close);
        this.pipelines.clear();
    }

    @Override
    public long getTimestampNow() {
        return System.nanoTime();
    }
    //#end

    @Override
    public CommandEncoderBackend createCommandEncoder() {
        return this.encoder;
    }

    @Override
    public GpuSampler createSampler(AddressMode u, AddressMode v, FilterMode min, FilterMode mag, int maxAnisotropy, OptionalDouble maxLod) {
        return new MetalSampler(u, v, min, mag, maxAnisotropy, maxLod);
    }

    @Override
    public GpuTexture createTexture(@Nullable String label, int usage, GpuFormat format, int width, int height, int layers, int mips) {
        return new MetalTexture(usage, label == null ? "texture" : label, format, width, height, layers, mips);
    }

    @Override
    public GpuTextureView createTextureView(GpuTexture texture, int base, int levels) {
        return new MetalTextureView((MetalTexture) texture, base, levels);
    }

    @Override
    public GpuBuffer createBuffer(@Nullable Supplier<String> label, int usage, long size) {
        return new MetalBuffer(usage, size);
    }

    @Override
    public GpuBuffer createBuffer(@Nullable Supplier<String> label, int usage, ByteBuffer data) {
        MetalBuffer b = new MetalBuffer(usage, data.remaining());
        MemoryUtil.memCopy(MemoryUtil.memAddress(data), CM.contents(b.pointer), data.remaining());
        return b;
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
    public GpuQueryPool createTimestampQueryPool(int size) {
        return new MetalQueryPool(size);
    }

    @Override
    public DeviceInfo getDeviceInfo() {
        return this.info;
    }

    @Override
    public void close() {
        //#if 26.2
        this.clearPipelineCache();
        //#end
        Recorder.finish();
    }
}
