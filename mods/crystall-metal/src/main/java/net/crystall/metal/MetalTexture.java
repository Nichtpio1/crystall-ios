package net.crystall.metal;

import com.mojang.blaze3d.textures.GpuTexture;
import com.mojang.blaze3d.textures.TextureFormat;
import net.minecraft.client.util.TextureAllocationException;

final class MetalTexture extends GpuTexture {
    final long pointer;
    private boolean closed;

    MetalTexture(int usage, String label, TextureFormat format, int width, int height, int layers, int mips) {
        super(usage, label, format, width, height, layers, mips);
        this.pointer = CM.newTexture(format(format), width, height, layers, mips, usage, label);
        if (this.pointer == 0) {
            throw new TextureAllocationException("Could not allocate texture of " + width + "x" + height + " for " + label);
        }
    }

    /** MTLPixelFormat */
    static int format(TextureFormat format) {
        return switch (format) {
            case RGBA8 -> 70;
            case RED8 -> 10;
            case RED8I -> 14;
            case DEPTH32 -> 252;
        };
    }

    @Override
    public boolean isClosed() {
        return this.closed;
    }

    @Override
    public void close() {
        if (!this.closed) {
            this.closed = true;
            Recorder.delete(Recorder.TEXTURE_KIND, this.pointer);
        }
    }
}
