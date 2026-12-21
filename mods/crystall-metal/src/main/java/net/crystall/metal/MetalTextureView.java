package net.crystall.metal;

import com.mojang.blaze3d.textures.GpuTextureView;

final class MetalTextureView extends GpuTextureView {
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
