package net.crystall.metal;

import com.mojang.blaze3d.buffers.GpuBuffer;
import java.nio.ByteBuffer;

final class MetalBuffer extends GpuBuffer {
    final long pointer;
    private boolean closed;

    MetalBuffer(int usage, long size) {
        super(usage, size);
        this.pointer = Recorder.buffer(size, usage);
    }

    @Override
    public boolean isClosed() {
        return this.closed;
    }

    @Override
    public void close() {
        if (!this.closed) {
            this.closed = true;
            Recorder.delete(Recorder.BUFFER, this.pointer);
        }
    }

    /** The memory is shared with the graphics chip, there is nothing to map or unmap. */
    record Mapped(ByteBuffer data) implements GpuBuffer.MappedView {
        @Override
        public void close() {
        }
    }
}
