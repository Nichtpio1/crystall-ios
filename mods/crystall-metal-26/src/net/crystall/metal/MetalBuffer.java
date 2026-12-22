package net.crystall.metal;

import java.nio.ByteBuffer;
import mc.GpuBuffer;
import mc.GpuBufferSlice;
import mc.base.GpuBuffer;
import org.lwjgl.system.MemoryUtil;

final class MetalBuffer extends BaseOf_GpuBuffer {
    private static final Runnable NOTHING = () -> {
    };
    final long pointer;
    private boolean closed;

    MetalBuffer(int usage, long size) {
        super(usage, size);
        this.pointer = Recorder.buffer(size, usage);
    }

    static long pointer(GpuBufferSlice slice) {
        return ((MetalBuffer) slice.buffer()).pointer;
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
    @Override
    public GpuBufferSlice.MappedView map(long offset, long length, boolean read, boolean write) {
        if (this.closed) {
            throw new IllegalStateException("Buffer already closed");
        }
        if (offset < 0 || length < 0 || offset + length > this.size() || length > Integer.MAX_VALUE) {
            throw new IllegalArgumentException("Cannot map " + length + " bytes at " + offset + " of a buffer of " + this.size());
        }
        ByteBuffer data = MemoryUtil.memByteBuffer(CM.contents(this.pointer) + offset, (int) length);
        return new GpuBufferSlice.MappedView(this.slice(offset, length), data, NOTHING);
    }
}
