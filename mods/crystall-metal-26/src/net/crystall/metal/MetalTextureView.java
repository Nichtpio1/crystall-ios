package net.crystall.metal;

import mc.base.GpuTextureView;

final class MetalTextureView extends BaseOf_GpuTextureView {
    final long pointer;
    private boolean closed;

    MetalTextureView(MetalTexture texture, int base, int levels) {
        super(texture, base, levels);
        this.pointer = CM.newView(texture.pointer, base, levels);
    }

    @Override
    public boolean isClosed() {
        return this.closed;
    }

    @Override
    public void close() {
        if (!this.closed) {
            this.closed = true;
            Recorder.delete(Recorder.VIEW, this.pointer);
        }
    }
}
