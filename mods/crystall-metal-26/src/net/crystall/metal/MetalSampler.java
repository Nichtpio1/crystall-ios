package net.crystall.metal;

import java.util.OptionalDouble;
import mc.AddressMode;
import mc.FilterMode;
import mc.GpuSampler;

//#if 26.3
final class MetalSampler implements GpuSampler {
//#else
final class MetalSampler extends GpuSampler {
//#end
    final long pointer;
    private final AddressMode u, v;
    private final FilterMode min, mag;
    private final int anisotropy;
    private final OptionalDouble maxLod;
    private boolean closed;

    MetalSampler(AddressMode u, AddressMode v, FilterMode min, FilterMode mag, int anisotropy, OptionalDouble maxLod) {
        this.u = u;
        this.v = v;
        this.min = min;
        this.mag = mag;
        this.anisotropy = anisotropy;
        this.maxLod = maxLod;
        this.pointer = CM.newSampler(
            u == AddressMode.CLAMP_TO_EDGE, v == AddressMode.CLAMP_TO_EDGE, min == FilterMode.LINEAR, mag == FilterMode.LINEAR, anisotropy, (float) maxLod.orElse(-1), false
        );
    }

    @Override
    public AddressMode getAddressModeU() {
        return this.u;
    }

    @Override
    public AddressMode getAddressModeV() {
        return this.v;
    }

    @Override
    public FilterMode getMinFilter() {
        return this.min;
    }

    @Override
    public FilterMode getMagFilter() {
        return this.mag;
    }

    @Override
    public int getMaxAnisotropy() {
        return this.anisotropy;
    }

    @Override
    public OptionalDouble getMaxLod() {
        return this.maxLod;
    }

    public boolean isClosed() {
        return this.closed;
    }

    @Override
    public void close() {
        if (!this.closed) {
            this.closed = true;
            Recorder.delete(Recorder.SAMPLER, this.pointer);
        }
    }
}
