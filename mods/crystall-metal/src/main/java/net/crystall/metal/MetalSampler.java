package net.crystall.metal;

import com.mojang.blaze3d.textures.AddressMode;
import com.mojang.blaze3d.textures.FilterMode;
import java.util.OptionalDouble;
import net.minecraft.client.gl.GpuSampler;

final class MetalSampler extends GpuSampler {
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
    public FilterMode getMinFilterMode() {
        return this.min;
    }

    @Override
    public FilterMode getMagFilterMode() {
        return this.mag;
    }

    @Override
    public int getMaxAnisotropy() {
        return this.anisotropy;
    }

    @Override
    public OptionalDouble getMaxLevelOfDetail() {
        return this.maxLod;
    }

    @Override
    public void close() {
        if (!this.closed) {
            this.closed = true;
            Recorder.delete(Recorder.SAMPLER, this.pointer);
        }
    }
}
