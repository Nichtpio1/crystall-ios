package net.crystall.metal;

import mc.GpuFormat;
import mc.base.GpuTexture;

final class MetalTexture extends BaseOf_GpuTexture {
    final long pointer;
    private boolean closed;

    MetalTexture(int usage, String label, GpuFormat format, int width, int height, int layers, int mips) {
        super(usage, label, format, width, height, layers, mips);
        this.pointer = CM.newTexture(Formats.pixel(format), width, height, layers, mips, usage, label);
        if (this.pointer == 0) {
            throw new IllegalStateException("Could not allocate texture of " + width + "x" + height + " for " + label);
        }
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
