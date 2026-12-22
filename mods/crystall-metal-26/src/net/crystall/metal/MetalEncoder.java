package net.crystall.metal;

import static net.crystall.metal.Recorder.d;
import static net.crystall.metal.Recorder.f;
import static net.crystall.metal.Recorder.i;
import static net.crystall.metal.Recorder.l;
import static net.crystall.metal.Recorder.op;

import java.nio.ByteBuffer;
import java.util.ArrayDeque;
import java.util.List;
import java.util.Optional;
import java.util.OptionalDouble;
import mc.CommandEncoderBackend;
import mc.GpuBuffer;
import mc.GpuBufferSlice;
import mc.GpuFence;
import mc.GpuQueryPool;
import mc.GpuTexture;
import mc.RenderPass;
import mc.RenderPassBackend;
import mc.RenderPassDescriptor;
import mc.TransientMemory;
import org.joml.Vector4f;
import org.joml.Vector4fc;
import org.jspecify.annotations.Nullable;
import org.lwjgl.system.MemoryUtil;

final class MetalEncoder implements CommandEncoderBackend {
    private static final Vector4fc NOTHING = new Vector4f();
    private final MetalDevice device;
    private final MetalMemory memory = new MetalMemory();

    private record Waiting(long serial, Runnable task) {
    }

    private final ArrayDeque<Waiting> waiting = new ArrayDeque<>();

    MetalEncoder(MetalDevice device) {
        this.device = device;
    }

    /** The end of a frame */
    @Override
    public void submit() {
        this.memory.frameEnds();
        Recorder.endFrame();
        long done = CM.done();
        while (!this.waiting.isEmpty() && this.waiting.peek().serial <= done) {
            this.waiting.poll().task.run();
        }
    }

    @Override
    public TransientMemory transientMemory() {
        return this.memory;
    }

    private static void color(Vector4fc c) {
        f(c.x());
        f(c.y());
        f(c.z());
        f(c.w());
    }

    @Override
    public RenderPassBackend createRenderPass(RenderPassDescriptor descriptor) {
        List<RenderPassDescriptor.Attachment<Optional<Vector4fc>>> colors = descriptor.colorAttachments();
        RenderPassDescriptor.Attachment<OptionalDouble> depth = descriptor.depthAttachment();
        //#if 26.3
        RenderPass.RenderArea area = descriptor.renderArea();
        //#else
        RenderPass.RenderArea area = descriptor.renderArea;
        //#end
        op(Recorder.BEGIN_PASS, colors.size(), 40 + colors.size() * 32);
        l(depth == null ? 0 : ((MetalTextureView) depth.textureView()).pointer);
        i(depth != null && depth.clearValue().isPresent() ? 1 : 0);
        i(0);
        d(depth == null ? 1 : depth.clearValue().orElse(1));
        i(area == null ? 0 : area.x());
        i(area == null ? 0 : area.y());
        i(area == null ? 1 << 20 : area.width());
        i(area == null ? 1 << 20 : area.height());
        for (RenderPassDescriptor.Attachment<Optional<Vector4fc>> c : colors) {
            l(c == null ? 0 : ((MetalTextureView) c.textureView()).pointer);
            i(c != null && c.clearValue().isPresent() ? 1 : 0);
            i(0);
            color(c == null ? NOTHING : c.clearValue().orElse(NOTHING));
        }
        return new MetalPass(this.device);
    }

    @Override
    public void submitRenderPass() {
        Recorder.passEnded();
    }

    private static void clear(@Nullable GpuTexture color, Vector4fc value, @Nullable GpuTexture depth, double z) {
        if (color != null) {
            op(Recorder.CLEAR_FLOAT, 0, 24);
            l(((MetalTexture) color).pointer);
            color(value);
        }
        if (depth != null) {
            op(Recorder.CLEAR, 2, 48);
            l(0);
            l(((MetalTexture) depth).pointer);
            l(0);
            d(z);
            l(0);
            l(0);
        }
    }

    @Override
    public void clearColorTexture(GpuTexture texture, Vector4fc color) {
        clear(texture, color, null, 0);
    }

    @Override
    public void clearColorAndDepthTextures(GpuTexture color, Vector4fc value, GpuTexture depth, double z) {
        clear(color, value, depth, z);
    }

    @Override
    //#if 26.3
    public void clearColorAndDepthTextures(GpuTexture color, Vector4fc value, GpuTexture depth, double z, int x, int y, int width, int height, int mip) {
        if (mip != 0) {
            throw new UnsupportedOperationException("Crystall Metal clears parts of the first mip level only");
        }
    //#else
    public void clearColorAndDepthTextures(GpuTexture color, Vector4fc value, GpuTexture depth, double z, int x, int y, int width, int height) {
    //#end
        op(Recorder.CLEAR_AREA, 0, 56);
        l(((MetalTexture) color).pointer);
        l(depth == null ? 0 : ((MetalTexture) depth).pointer);
        color(value);
        d(z);
        i(x);
        i(y);
        i(width);
        i(height);
    }

    @Override
    public void clearDepthTexture(GpuTexture depth, double z) {
        clear(null, NOTHING, depth, z);
    }

    private static void copy(int op, long target, long targetOffset, long source, long sourceOffset, long size) {
        op(op, 0, 40);
        l(target);
        l(targetOffset);
        l(source);
        l(sourceOffset);
        l(size);
    }

    @Override
    public void writeToBuffer(GpuBufferSlice target, ByteBuffer data) {
        int size = data.remaining();
        if (size == 0) {
            return;
        }
        Recorder.upload(size);
        MemoryUtil.memCopy(MemoryUtil.memAddress(data), Recorder.upAddress, size);
        copy(Recorder.WRITE_BUFFER, MetalBuffer.pointer(target), target.offset(), Recorder.upBuffer, Recorder.upOffset, size);
        Recorder.uploaded();
    }

    @Override
    public void copyToBuffer(GpuBufferSlice source, GpuBufferSlice target) {
        copy(Recorder.COPY_BUFFER, MetalBuffer.pointer(target), target.offset(), MetalBuffer.pointer(source), source.offset(), source.length());
    }

    @Override
    public void writeToTexture(GpuTexture target, ByteBuffer source, int mip, int layer, int x, int y, int width, int height) {
        if (width <= 0 || height <= 0) {
            return;
        }
        long row = (long) width * target.getFormat().blockSize();
        Recorder.upload(row * height);
        MemoryUtil.memCopy(MemoryUtil.memAddress(source), Recorder.upAddress, row * height);
        write((MetalTexture) target, Recorder.upBuffer, Recorder.upOffset, row, mip, layer, x, y, width, height);
        Recorder.uploaded();
    }

    private static void write(MetalTexture target, long buffer, long offset, long row, int mip, int layer, int x, int y, int width, int height) {
        op(Recorder.WRITE_TEXTURE, mip | layer << 8, 48);
        l(target.pointer);
        l(buffer);
        l(offset);
        i(x);
        i(y);
        i(width);
        i(height);
        l(row);
    }

    @Override
    public void copyBufferToTexture(
        GpuBufferSlice source, int sourceX, int sourceY, int sourceWidth, int sourceHeight, GpuTexture target, int x, int y, int width, int height, int mip, int layer
    ) {
        long pixel = target.getFormat().blockSize(), row = sourceWidth * pixel;
        write((MetalTexture) target, MetalBuffer.pointer(source), source.offset() + sourceY * row + sourceX * pixel, row, mip, layer, x, y, width, height);
    }

    @Override
    public void copyTextureToBuffer(GpuTexture source, GpuBuffer target, long offset, Runnable done, int mip) {
        this.copyTextureToBuffer(source, target, offset, done, mip, 0, 0, source.getWidth(mip), source.getHeight(mip));
    }

    @Override
    public void copyTextureToBuffer(GpuTexture source, GpuBuffer target, long offset, Runnable done, int mip, int x, int y, int width, int height) {
        op(Recorder.TEXTURE_TO_BUFFER, mip, 40);
        l(((MetalTexture) source).pointer);
        l(((MetalBuffer) target).pointer);
        l(offset);
        i(x);
        i(y);
        i(width);
        i(height);
        this.waiting.add(new Waiting(Recorder.serial(), done));
    }

    @Override
    public void copyTextureToTexture(GpuTexture source, GpuTexture target, int mip, int intoX, int intoY, int sourceX, int sourceY, int width, int height) {
        op(Recorder.TEXTURE_TO_TEXTURE, mip, 40);
        l(((MetalTexture) source).pointer);
        l(((MetalTexture) target).pointer);
        i(intoX);
        i(intoY);
        i(sourceX);
        i(sourceY);
        i(width);
        i(height);
    }

    @Override
    public GpuFence createFence() {
        long serial = Recorder.serial();
        return new GpuFence() {
            @Override
            public void close() {
            }

            @Override
            public boolean awaitCompletion(long nanos) {
                // Not Recorder.await: it would end the frame in the middle
                return serial < Recorder.serial() ? CM.done() >= serial || nanos > 0 && CM.await(serial, nanos) : false;
            }
        };
    }

    @Override
    public void writeTimestamp(GpuQueryPool pool, int index) {
        ((MetalQueryPool) pool).mark(index);
    }
}
