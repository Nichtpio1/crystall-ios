package net.crystall.metal;

import com.mojang.blaze3d.buffers.GpuBuffer;
import com.mojang.blaze3d.buffers.GpuBufferSlice;
import com.mojang.blaze3d.buffers.GpuFence;
import com.mojang.blaze3d.systems.CommandEncoder;
import com.mojang.blaze3d.systems.GpuQuery;
import com.mojang.blaze3d.systems.RenderPass;
import com.mojang.blaze3d.systems.RenderSystem;
import com.mojang.blaze3d.textures.GpuTexture;
import com.mojang.blaze3d.textures.GpuTextureView;
import java.nio.ByteBuffer;
import java.util.OptionalDouble;
import java.util.OptionalInt;
import java.util.OptionalLong;
import java.util.function.Supplier;
import net.minecraft.client.texture.NativeImage;
import org.jspecify.annotations.Nullable;
import org.lwjgl.system.MemoryUtil;

import static net.crystall.metal.Recorder.d;
import static net.crystall.metal.Recorder.i;
import static net.crystall.metal.Recorder.l;
import static net.crystall.metal.Recorder.op;

final class MetalEncoder implements CommandEncoder {
    private final MetalDevice device;
    private boolean passOpen;

    MetalEncoder(MetalDevice device) {
        this.device = device;
    }

    private void noPass() {
        if (this.passOpen) {
            throw new IllegalStateException("Close the existing render pass before performing additional commands");
        }
    }

    void passClosed() {
        this.passOpen = false;
        Recorder.passEnded();
    }

    @Override
    public RenderPass createRenderPass(Supplier<String> label, GpuTextureView color, OptionalInt clearColor) {
        return this.createRenderPass(label, color, clearColor, null, OptionalDouble.empty());
    }

    @Override
    public RenderPass createRenderPass(
        Supplier<String> label, GpuTextureView color, OptionalInt clearColor, @Nullable GpuTextureView depth, OptionalDouble clearDepth
    ) {
        this.noPass();
        if (color.isClosed() || depth != null && depth.isClosed()) {
            throw new IllegalStateException("A texture of this render pass is closed");
        }
        this.passOpen = true;
        if (ShaderRenderer.redirects(color)) {
            ShaderRenderer.beginPass(depth);
            return new MetalPass(this.device, this, true);
        }
        op(Recorder.BEGIN, (clearColor.isPresent() ? 1 : 0) | (clearDepth.isPresent() ? 2 : 0), 32);
        l(((MetalTextureView) color).pointer);
        l(depth == null ? 0 : ((MetalTextureView) depth).pointer);
        i(clearColor.orElse(0));
        i(0);
        d(clearDepth.orElse(1));
        return new MetalPass(this.device, this, false);
    }

    /** For the shadow map; its attachments are set already */
    MetalPass shadowPass() {
        this.noPass();
        this.passOpen = true;
        return new MetalPass(this.device, this, false);
    }

    private void clear(int flags, @Nullable GpuTexture color, int argb, @Nullable GpuTexture depth, double z, int x, int y, int width, int height) {
        this.noPass();
        if (color != null && color.isClosed() || depth != null && depth.isClosed()) {
            throw new IllegalStateException("Can't clear a closed texture");
        }
        op(Recorder.CLEAR, flags, 48);
        l(color == null ? 0 : ((MetalTexture) color).pointer);
        l(depth == null ? 0 : ((MetalTexture) depth).pointer);
        i(argb);
        i(0);
        d(z);
        i(x);
        i(y);
        i(width);
        i(height);
    }

    @Override
    public void clearColorTexture(GpuTexture texture, int color) {
        this.clear(1, texture, color, null, 1, 0, 0, 0, 0);
    }

    @Override
    public void clearColorAndDepthTextures(GpuTexture color, int argb, GpuTexture depth, double z) {
        if (ShaderRenderer.redirects(color)) {
            this.clear(2, null, 0, depth, z, 0, 0, 0, 0);
            return;
        }
        this.clear(3, color, argb, depth, z, 0, 0, 0, 0);
    }

    @Override
    public void clearColorAndDepthTextures(GpuTexture color, int argb, GpuTexture depth, double z, int x, int y, int width, int height) {
        this.clear(7, color, argb, depth, z, x, y, width, height);
    }

    @Override
    public void clearDepthTexture(GpuTexture texture, double z) {
        this.clear(2, null, 0, texture, z, 0, 0, 0, 0);
    }

    @Override
    public void writeToBuffer(GpuBufferSlice slice, ByteBuffer source) {
        this.noPass();
        MetalBuffer b = (MetalBuffer) slice.buffer();
        int size = source.remaining();
        if (b.isClosed()) {
            throw new IllegalStateException("Buffer already closed");
        }
        if (size > slice.length() || slice.offset() + slice.length() > b.size()) {
            throw new IllegalArgumentException("Cannot write " + size + " bytes at " + slice.offset() + " into a slice of " + slice.length() + " and a buffer of " + b.size());
        }
        if (size == 0) {
            return;
        }
        Recorder.upload(size);
        MemoryUtil.memCopy(MemoryUtil.memAddress(source), Recorder.upAddress, size);
        copy(Recorder.WRITE_BUFFER, b.pointer, slice.offset(), Recorder.upBuffer, Recorder.upOffset, size);
        Recorder.uploaded();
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
    public GpuBuffer.MappedView mapBuffer(GpuBuffer buffer, boolean read, boolean write) {
        return this.mapBuffer(buffer.slice(), read, write);
    }

    @Override
    public GpuBuffer.MappedView mapBuffer(GpuBufferSlice slice, boolean read, boolean write) {
        this.noPass();
        MetalBuffer b = (MetalBuffer) slice.buffer();
        if (b.isClosed()) {
            throw new IllegalStateException("Buffer already closed");
        }
        if ((b.usage() & (GpuBuffer.USAGE_MAP_READ | GpuBuffer.USAGE_MAP_WRITE)) == 0) {
            throw new IllegalStateException("Buffer is not readable or writable");
        }
        if (slice.offset() + slice.length() > b.size() || slice.length() > Integer.MAX_VALUE) {
            throw new IllegalArgumentException("Cannot map " + slice.length() + " bytes at " + slice.offset() + " of a buffer of " + b.size());
        }
        return new MetalBuffer.Mapped(MemoryUtil.memByteBuffer(CM.contents(b.pointer) + slice.offset(), (int) slice.length()));
    }

    @Override
    public void copyToBuffer(GpuBufferSlice from, GpuBufferSlice to) {
        this.noPass();
        if (from.buffer().isClosed() || to.buffer().isClosed()) {
            throw new IllegalStateException("Buffer already closed");
        }
        if (from.length() != to.length()) {
            throw new IllegalArgumentException("Cannot copy from slice of size " + from.length() + " to slice of size " + to.length());
        }
        copy(Recorder.COPY_BUFFER, ((MetalBuffer) to.buffer()).pointer, to.offset(), ((MetalBuffer) from.buffer()).pointer, from.offset(), from.length());
    }

    @Override
    public void writeToTexture(GpuTexture target, NativeImage source) {
        if (source.getWidth() != target.getWidth(0) || source.getHeight() != target.getHeight(0)) {
            throw new IllegalArgumentException(
                "Cannot replace texture of size " + target.getWidth(0) + "x" + target.getHeight(0) + " with image of size " + source.getWidth() + "x" + source.getHeight()
            );
        }
        this.writeToTexture(target, source, 0, 0, 0, 0, source.getWidth(), source.getHeight(), 0, 0);
    }

    @Override
    public void writeToTexture(GpuTexture target, NativeImage source, int mip, int layer, int x, int y, int width, int height, int skipPixels, int skipRows) {
        if (skipPixels + width > source.getWidth() || skipRows + height > source.getHeight()) {
            throw new IllegalArgumentException(
                "Copy source (" + source.getWidth() + "x" + source.getHeight() + ") is not large enough to read " + width + "x" + height + " from " + skipPixels + "x" + skipRows
            );
        }
        int channels = source.getFormat().getChannelCount();
        long row = (long) source.getWidth() * channels;
        this.write((MetalTexture) target, source.imageId() + skipRows * row + (long) skipPixels * channels, row, channels, mip, layer, x, y, width, height);
    }

    @Override
    public void writeToTexture(GpuTexture target, ByteBuffer source, NativeImage.Format format, int mip, int layer, int x, int y, int width, int height) {
        int channels = format.getChannelCount();
        if ((long) width * height * channels > source.remaining()) {
            throw new IllegalArgumentException("Copy would overrun the source buffer (" + source.remaining() + " bytes for " + width + "x" + height + " of " + format + ")");
        }
        this.write((MetalTexture) target, MemoryUtil.memAddress(source), (long) width * channels, channels, mip, layer, x, y, width, height);
    }

    private void write(MetalTexture target, long source, long sourceRow, int channels, int mip, int layer, int x, int y, int width, int height) {
        this.noPass();
        if (target.isClosed()) {
            throw new IllegalStateException("Destination texture is closed");
        }
        if (mip < 0 || mip >= target.getMipLevels() || layer >= target.getDepthOrLayers()) {
            throw new IllegalArgumentException("Invalid mipLevel " + mip + " or layer " + layer);
        }
        if (x + width > target.getWidth(mip) || y + height > target.getHeight(mip)) {
            throw new IllegalArgumentException(
                "Dest texture (" + target.getWidth(mip) + "x" + target.getHeight(mip) + ") is not large enough to write " + width + "x" + height + " at " + x + "x" + y
            );
        }
        if (width <= 0 || height <= 0) {
            return;
        }
        int size = target.getFormat().pixelSize();
        long row = (long) width * size;
        Recorder.upload(row * height);
        CM.copyPixels(source, sourceRow, channels, Recorder.upAddress, row, size, width, height);
        op(Recorder.WRITE_TEXTURE, mip | layer << 8, 48);
        l(target.pointer);
        l(Recorder.upBuffer);
        l(Recorder.upOffset);
        i(x);
        i(y);
        i(width);
        i(height);
        l(row);
        Recorder.uploaded();
    }

    @Override
    public void copyTextureToBuffer(GpuTexture source, GpuBuffer target, long offset, Runnable done, int mip) {
        this.copyTextureToBuffer(source, target, offset, done, mip, 0, 0, source.getWidth(mip), source.getHeight(mip));
    }

    @Override
    public void copyTextureToBuffer(GpuTexture source, GpuBuffer target, long offset, Runnable done, int mip, int x, int y, int width, int height) {
        this.noPass();
        if (source.isClosed() || target.isClosed()) {
            throw new IllegalStateException("Source texture or destination buffer is closed");
        }
        if ((long) width * height * source.getFormat().pixelSize() + offset > target.size()) {
            throw new IllegalArgumentException("Buffer of size " + target.size() + " is not large enough to hold " + width + "x" + height + " pixels from offset " + offset);
        }
        op(Recorder.TEXTURE_TO_BUFFER, mip, 40);
        l(((MetalTexture) source).pointer);
        l(((MetalBuffer) target).pointer);
        l(offset);
        i(x);
        i(y);
        i(width);
        i(height);
        RenderSystem.queueFencedTask(done);
    }

    @Override
    public void copyTextureToTexture(GpuTexture source, GpuTexture target, int mip, int intoX, int intoY, int sourceX, int sourceY, int width, int height) {
        this.noPass();
        if (source.isClosed() || target.isClosed()) {
            throw new IllegalStateException("Source or destination texture is closed");
        }
        if (intoX + width > target.getWidth(mip) || intoY + height > target.getHeight(mip) || sourceX + width > source.getWidth(mip) || sourceY + height > source.getHeight(mip)) {
            throw new IllegalArgumentException("Copy of " + width + "x" + height + " does not fit into the textures");
        }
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
    public void presentTexture(GpuTextureView texture) {
        this.noPass();
        op(Recorder.PRESENT, 0, 8);
        l(((MetalTextureView) texture).pointer);
    }

    @Override
    public GpuFence createFence() {
        this.noPass();
        long serial = Recorder.serial();
        return new GpuFence() {
            @Override
            public void close() {
            }

            @Override
            public boolean awaitCompletion(long nanos) {
                return Recorder.await(serial, nanos);
            }
        };
    }

    @Override
    public GpuQuery timerQueryBegin() {
        return new GpuQuery() {
            @Override
            public OptionalLong getValue() {
                return OptionalLong.of(CM.gpuTime());
            }

            @Override
            public void close() {
            }
        };
    }

    @Override
    public void timerQueryEnd(GpuQuery query) {
    }
}
