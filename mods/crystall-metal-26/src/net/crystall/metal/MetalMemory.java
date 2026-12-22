package net.crystall.metal;

import java.nio.ByteBuffer;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.List;
import mc.GpuBufferSlice;
import mc.TransientMemory;
import org.lwjgl.system.MemoryUtil;

/** Memory for one frame. Processor and graphics chip share it, so all kinds are the same here. */
final class MetalMemory implements TransientMemory {
    private static final int SIZE = 4 << 20;
    private static final int USAGE = 1023 & ~4;

    private record Block(MetalBuffer buffer, long serial) {
    }

    private final ArrayDeque<Block> used = new ArrayDeque<>();
    private MetalBuffer block;
    private long position;

    private static MetalBuffer next(ArrayDeque<Block> used, MetalBuffer old) {
        if (old != null) {
            used.add(new Block(old, Recorder.serial()));
        }
        Block first = used.peek();
        if (first != null && CM.done() >= first.serial) {
            return used.poll().buffer;
        }
        return new MetalBuffer(USAGE, SIZE);
    }

    private GpuBufferSlice take(long size, long alignment) {
        alignment = Math.max(16, alignment);
        size = Math.max(size, 1);
        if (size > SIZE / 2) {
            MetalBuffer big = new MetalBuffer(USAGE, size);
            GpuBufferSlice slice = big.slice(0, size);
            // The native side keeps it until the frame is done
            this.big.add(big);
            return slice;
        }
        long at = (this.position + alignment - 1) / alignment * alignment;
        if (this.block == null || at + size > SIZE) {
            this.block = next(this.used, this.block);
            at = 0;
        }
        this.position = at + size;
        return this.block.slice(at, size);
    }

    private final List<MetalBuffer> big = new ArrayList<>();

    void frameEnds() {
        this.big.forEach(MetalBuffer::close);
        this.big.clear();
    }

    @Override
    public ByteBuffer allocateCpu(long size, long alignment, long minimum, long element) {
        return this.take(size, alignment).map(true, true).data();
    }

    @Override
    public GpuBufferSlice.MappedView allocateStaging(long size, long alignment, int usage, long minimum, long element) {
        return this.take(size, alignment).map(true, true);
    }

    @Override
    public GpuBufferSlice allocateGpu(long size, long alignment, int usage, long minimum, long element) {
        return this.take(size, alignment);
    }

    @Override
    public GpuBufferSlice.MappedView allocateGpuMapped(long size, long alignment, int usage, long minimum, long element) {
        return this.take(size, alignment).map(true, true);
    }

    @Override
    public GpuBufferSlice uploadStaging(List<ByteBuffer> data, long alignment, int usage, long minimum, long element) {
        return this.uploadGpu(data, alignment, usage, minimum, element);
    }

    @Override
    public GpuBufferSlice uploadGpu(List<ByteBuffer> data, long alignment, int usage, long minimum, long element) {
        long size = 0;
        for (ByteBuffer b : data) {
            size += b.remaining();
        }
        GpuBufferSlice slice = this.take(size, alignment);
        long to = CM.contents(MetalBuffer.pointer(slice)) + slice.offset();
        for (ByteBuffer b : data) {
            MemoryUtil.memCopy(MemoryUtil.memAddress(b), to, b.remaining());
            to += b.remaining();
        }
        return slice;
    }

    @Override
    public List<GpuBufferSlice> multiUploadStaging(List<ByteBuffer> data, long alignment, int usage) {
        return this.multiUploadGpu(data, alignment, usage);
    }

    @Override
    public List<GpuBufferSlice> multiUploadGpu(List<ByteBuffer> data, long alignment, int usage) {
        List<GpuBufferSlice> r = new ArrayList<>(data.size());
        for (ByteBuffer b : data) {
            r.add(this.uploadGpu(List.of(b), alignment, usage, b.remaining(), 1));
        }
        return r;
    }
}
