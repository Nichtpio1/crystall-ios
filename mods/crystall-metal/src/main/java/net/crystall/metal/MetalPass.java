package net.crystall.metal;

import com.mojang.blaze3d.buffers.GpuBuffer;
import com.mojang.blaze3d.buffers.GpuBufferSlice;
import com.mojang.blaze3d.pipeline.RenderPipeline;
import com.mojang.blaze3d.systems.RenderPass;
import com.mojang.blaze3d.textures.FilterMode;
import com.mojang.blaze3d.textures.GpuTextureView;
import com.mojang.blaze3d.vertex.VertexFormat;
import java.util.Collection;
import java.util.function.BiConsumer;
import java.util.function.Supplier;
import net.minecraft.client.gl.GpuSampler;
import org.jspecify.annotations.Nullable;

import static net.crystall.metal.Recorder.i;
import static net.crystall.metal.Recorder.l;
import static net.crystall.metal.Recorder.op;

final class MetalPass implements RenderPass {
    private final MetalDevice device;
    private final MetalEncoder encoder;
    private @Nullable RenderPipeline pipeline;
    private @Nullable GpuBuffer vertices, indices;
    private VertexFormat.@Nullable IndexType indexType;
    private boolean closed;
    /** Drawn with a shader pack */
    private final boolean pack;
    private boolean skip;

    MetalPass(MetalDevice device, MetalEncoder encoder, boolean pack) {
        this.device = device;
        this.encoder = encoder;
        this.pack = pack;
    }

    @Override
    public void pushDebugGroup(Supplier<String> label) {
    }

    @Override
    public void popDebugGroup() {
    }

    @Override
    public void setPipeline(RenderPipeline pipeline) {
        if (this.pipeline != pipeline) {
            this.pipeline = pipeline;
            long p = this.pack ? ShaderRenderer.pipeline(pipeline, this.device) : this.device.pipeline(pipeline).pointer();
            this.skip = p == 0;
            op(Recorder.PIPELINE, 0, 8);
            l(p);
        }
    }

    @Override
    public void bindTexture(String name, @Nullable GpuTextureView view, @Nullable GpuSampler sampler) {
        String alias = this.pack ? ShaderRenderer.alias(name) : null;
        if (alias != null) {
            if (alias.equals("gtexture") && view != null && sampler instanceof MetalSampler s && s.getMagFilterMode() == FilterMode.LINEAR) {
                // Minecraft's own shader makes the blocks crisp again, packs expect them to be
                op(Recorder.TEXTURE, Recorder.name(alias), 16);
                l(((MetalTextureView) view).pointer);
                l(ShaderRenderer.crisp());
            } else {
                this.texture(alias, view, sampler);
            }
        }
        this.texture(name, view, sampler);
    }

    private void texture(String name, @Nullable GpuTextureView view, @Nullable GpuSampler sampler) {
        op(Recorder.TEXTURE, Recorder.name(name), 16);
        l(view == null || sampler == null ? 0 : ((MetalTextureView) view).pointer);
        l(sampler == null ? 0 : ((MetalSampler) sampler).pointer);
    }

    @Override
    public void setUniform(String name, GpuBuffer buffer) {
        this.uniform(name, (MetalBuffer) buffer, 0);
    }

    @Override
    public void setUniform(String name, GpuBufferSlice slice) {
        this.uniform(name, (MetalBuffer) slice.buffer(), slice.offset());
    }

    private void uniform(String name, MetalBuffer buffer, long offset) {
        op(Recorder.UNIFORM, Recorder.name(name), 16);
        l(buffer.pointer);
        l(offset);
    }

    @Override
    public void enableScissor(int x, int y, int width, int height) {
        op(Recorder.SCISSOR, 1, 16);
        i(x);
        i(y);
        i(width);
        i(height);
    }

    @Override
    public void disableScissor() {
        op(Recorder.SCISSOR, 0, 16);
        l(0);
        l(0);
    }

    @Override
    public void setVertexBuffer(int index, GpuBuffer buffer) {
        if (index != 0) {
            throw new IllegalArgumentException("Vertex buffer slot is out of range: " + index);
        }
        if (this.vertices != buffer) {
            this.vertices = buffer;
            op(Recorder.VERTICES, 0, 8);
            l(((MetalBuffer) buffer).pointer);
        }
    }

    @Override
    public void setIndexBuffer(GpuBuffer buffer, VertexFormat.IndexType type) {
        if (this.indices != buffer || this.indexType != type) {
            this.indices = buffer;
            this.indexType = type;
            op(Recorder.INDICES, type == VertexFormat.IndexType.INT ? 1 : 0, 8);
            l(buffer == null ? 0 : ((MetalBuffer) buffer).pointer);
        }
    }

    @Override
    public void drawIndexed(int baseVertex, int firstIndex, int count, int instances) {
        this.open();
        if (this.skip) {
            return;
        }
        op(Recorder.DRAW_INDEXED, instances, 16);
        i(baseVertex);
        i(firstIndex);
        i(count);
        i(0);
    }

    private void open() {
        if (this.closed) {
            throw new IllegalStateException("Can't use a closed render pass");
        }
    }

    @Override
    public <T> void drawMultipleIndexed(
        Collection<RenderObject<T>> objects, @Nullable GpuBuffer buffer, VertexFormat.@Nullable IndexType type, Collection<String> skipped, T object
    ) {
        this.open();
        if (type == null) {
            type = VertexFormat.IndexType.SHORT;
        }
        UniformUploader uploader = this::setUniform;
        for (RenderObject<T> o : objects) {
            this.setIndexBuffer(o.indexBuffer() == null ? buffer : o.indexBuffer(), o.indexType() == null ? type : o.indexType());
            this.setVertexBuffer(o.slot(), o.vertexBuffer());
            BiConsumer<T, UniformUploader> uniforms = o.uniformUploaderConsumer();
            if (uniforms != null) {
                uniforms.accept(object, uploader);
            }
            this.drawIndexed(0, o.firstIndex(), o.indexCount(), 1);
        }
    }

    @Override
    public void draw(int offset, int count) {
        this.open();
        if (this.skip) {
            return;
        }
        op(Recorder.DRAW, 1, 8);
        i(offset);
        i(count);
    }

    @Override
    public void close() {
        if (!this.closed) {
            this.closed = true;
            this.encoder.passClosed();
        }
    }
}
