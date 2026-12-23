package net.crystall.metal;

import static net.crystall.metal.Recorder.i;
import static net.crystall.metal.Recorder.l;
import static net.crystall.metal.Recorder.op;

import java.nio.ByteBuffer;
import java.nio.IntBuffer;
import java.util.Collection;
import java.util.function.BiConsumer;
import java.util.function.Supplier;
import mc.GpuBuffer;
import mc.GpuBufferSlice;
import mc.GpuQueryPool;
import mc.GpuSampler;
import mc.FilterMode;
import mc.GpuTextureView;
import mc.IndexType;
import mc.RenderPass;
import mc.RenderPassBackend;
import org.jspecify.annotations.Nullable;
import org.lwjgl.PointerBuffer;
//#if 26.3
import mc.BackendRenderPipeline;
import mc.TextureViewAndSampler;
//#if 26.4
import mc.RenderPassDescriptor;
//#end
//#else
import mc.RenderPipeline;
//#end

final class MetalPass implements RenderPassBackend {
    private final MetalDevice device;
    private @Nullable Object pipeline;
    private boolean works;
    private @Nullable GpuBuffer indices;
    private @Nullable IndexType indexType;

    MetalPass(MetalDevice device) {
        this.device = device;
    }

    /** Drawn with a shader pack */
    boolean pack;
    private static final int GTEXTURE = Recorder.name("gtexture");

    //#if 26.3

    /** After something else was drawn in between: nothing is bound any more */
    void again() {
        this.pipeline = null;
        this.indices = null;
    }

    private static void both(MetalPipeline p, int index, @Nullable Object value) {
        if (index >= p.names.length) {
            return;
        }
        if (value instanceof GpuBufferSlice slice) {
            uniform(p.names[index], MetalBuffer.pointer(slice), slice.offset());
        } else if (value instanceof TextureViewAndSampler t) {
            texture(p.names[index], t.view(), t.sampler());
            if (p.aliases[index] >= 0) {
                texture(p.aliases[index], t.view(), t.sampler());
                if (t.view() != null && t.sampler() != null && p.aliases[index] == GTEXTURE && t.sampler().getMagFilter() == FilterMode.LINEAR) {
                    // Minecraft's own shader makes the blocks crisp again, packs expect them to be
                    op(Recorder.TEXTURE, GTEXTURE, 16);
                    l(((MetalTextureView) t.view()).pointer);
                    l(ShaderRenderer.crisp());
                }
            }
        }
    }
    //#end

    @Override
    public void pushDebugGroup(Supplier<String> label) {
    }

    @Override
    public void popDebugGroup() {
    }

    private void use(Object key, MetalPipeline p) {
        this.pipeline = key;
        this.works = p.isValid();
        op(Recorder.PIPELINE, 0, 8);
        l(p.pointer);
    }

    private static void texture(int name, @Nullable GpuTextureView view, @Nullable GpuSampler sampler) {
        op(Recorder.TEXTURE, name, 16);
        l(view == null || sampler == null ? 0 : ((MetalTextureView) view).pointer);
        l(sampler == null ? 0 : ((MetalSampler) sampler).pointer);
    }

    private static void uniform(int name, long buffer, long offset) {
        op(Recorder.UNIFORM, name, 16);
        l(buffer);
        l(offset);
    }

    //#if 26.4
    RenderPassDescriptor descriptor;
    private int step;

    @Override
    public void nextSubpass() {
        this.pipeline = null;
        this.pack = MetalEncoder.beginStep(this.descriptor, ++this.step);
    }

    @Override
    public void setViewport(int x, int y, int width, int height) {
        op(Recorder.VIEWPORT, 0, 16);
        i(x);
        i(y);
        i(width);
        i(height);
    }

    /** A picture an earlier step has drawn, read without a sampler */
    private static void input(int name, @Nullable GpuTextureView view) {
        op(Recorder.TEXTURE, name, 16);
        l(view == null ? 0 : ((MetalTextureView) view).pointer);
        l(0);
    }
    //#end

    //#if 26.3
    private static int[] numbers = new int[0];

    /** The bindings have no names here, only numbers (see MetalPipeline) */
    private static int number(int index) {
        if (index >= numbers.length) {
            int[] more = new int[index + 16];
            for (int k = 0; k < more.length; k++) {
                more[k] = Recorder.name("#" + k);
            }
            numbers = more;
        }
        return numbers[index];
    }

    @Override
    public void setPipeline(BackendRenderPipeline pipeline) {
        if (this.pipeline != pipeline && this.pack) {
            this.pipeline = pipeline;
            ((MetalPipeline) pipeline).name();
            long p = ShaderRenderer.pipeline((MetalPipeline) pipeline, this.device);
            this.works = p != 0;
            op(Recorder.PIPELINE, 0, 8);
            l(p);
        } else if (this.pipeline != pipeline) {
            this.use(pipeline, (MetalPipeline) pipeline);
            //#if 26.4
            int[] inputs = ((MetalPipeline) pipeline).inputs;
            for (int k = 0; k < inputs.length; k += 2) {
                input(number(inputs[k]), MetalEncoder.view(this.descriptor, this.descriptor.layout().subpass(this.step).inputAttachments().getByte(inputs[k + 1])));
            }
            //#end
        }
    }

    @Override
    public void setUniform(int index, @Nullable Object value) {
        if (this.pack && this.pipeline != null) {
            both((MetalPipeline) this.pipeline, index, value);
        }
        if (value instanceof GpuBufferSlice slice) {
            uniform(number(index), MetalBuffer.pointer(slice), slice.offset());
        } else if (value instanceof TextureViewAndSampler t) {
            texture(number(index), t.view(), t.sampler());
        //#if 26.4
        } else if (value instanceof GpuTextureView view) {
            input(number(index), view);
        //#end
        }
    }

    @Override
    public void pushConstants(ByteBuffer value) {
        int size = value.remaining(), words = (size + 7) / 8;
        op(Recorder.PUSH, size, words * 8);
        for (int k = 0; k < words; k++) {
            long word = 0;
            for (int b = 0; b < 8 && k * 8 + b < size; b++) {
                word |= (value.get(value.position() + k * 8 + b) & 255L) << b * 8;
            }
            l(word);
        }
    }
    //#else
    @Override
    public void setPipeline(RenderPipeline pipeline) {
        if (this.pipeline != pipeline && this.pack) {
            this.pipeline = pipeline;
            long p = ShaderRenderer.pipeline(this.device.pipeline(pipeline), this.device);
            this.works = p != 0;
            op(Recorder.PIPELINE, 0, 8);
            l(p);
        } else if (this.pipeline != pipeline) {
            this.use(pipeline, this.device.pipeline(pipeline));
        }
    }

    @Override
    public void bindTexture(String name, @Nullable GpuTextureView view, @Nullable GpuSampler sampler) {
        texture(Recorder.name(name), view, sampler);
        String alias = this.pack ? ShaderRenderer.alias(name) : null;
        if (alias != null) {
            int n = Recorder.name(alias);
            texture(n, view, sampler);
            if (view != null && sampler != null && n == GTEXTURE && sampler.getMagFilter() == FilterMode.LINEAR) {
                // Minecraft's own shader makes the blocks crisp again, packs expect them to be
                op(Recorder.TEXTURE, GTEXTURE, 16);
                l(((MetalTextureView) view).pointer);
                l(ShaderRenderer.crisp());
            }
        }
    }

    @Override
    public void setUniform(String name, GpuBuffer buffer) {
        uniform(Recorder.name(name), ((MetalBuffer) buffer).pointer, 0);
    }

    @Override
    public void setUniform(String name, GpuBufferSlice slice) {
        uniform(Recorder.name(name), MetalBuffer.pointer(slice), slice.offset());
    }

    @Override
    public <T> void drawMultipleIndexed(
        Collection<RenderPass.Draw<T>> draws, @Nullable GpuBuffer buffer, @Nullable IndexType type, Collection<String> dynamic, T argument
    ) {
        for (RenderPass.Draw<T> draw : draws) {
            BiConsumer<T, RenderPass.UniformUploader> uniforms = draw.uniformUploaderConsumer();
            if (uniforms != null) {
                uniforms.accept(argument, this::setUniform);
            }
            this.setIndexBuffer(draw.indexBuffer() == null ? buffer : draw.indexBuffer(), draw.indexType() == null ? type : draw.indexType());
            this.setVertexBuffer(draw.slot(), draw.vertexBuffer().slice());
            this.drawIndexed(draw.indexCount(), 1, draw.firstIndex(), draw.baseVertex(), 0);
        }
    }
    //#end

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
    public void setVertexBuffer(int slot, @Nullable GpuBufferSlice buffer) {
        op(Recorder.VERTICES_AT, slot, 16);
        l(buffer == null ? 0 : MetalBuffer.pointer(buffer));
        l(buffer == null ? 0 : buffer.offset());
    }

    @Override
    public void setIndexBuffer(GpuBuffer buffer, IndexType type) {
        if (this.indices != buffer || this.indexType != type) {
            this.indices = buffer;
            this.indexType = type;
            op(Recorder.INDICES, type == IndexType.INT ? 1 : 0, 8);
            l(buffer == null ? 0 : ((MetalBuffer) buffer).pointer);
        }
    }

    @Override
    public void drawIndexed(int count, int instances, int first, int baseVertex, int firstInstance) {
        if (this.works) {
            op(Recorder.DRAW_INDEXED_FULL, instances, 16);
            i(first);
            i(count);
            i(baseVertex);
            i(firstInstance);
        }
    }

    @Override
    public void multiDrawIndexed(IntBuffer draws, int instances, int firstInstance, int count) {
        int at = draws.position();
        for (int k = 0; k < count; k++, at += 3) {
            this.drawIndexed(draws.get(at + 1), instances, draws.get(at), draws.get(at + 2), firstInstance);
        }
    }

    @Override
    public void multiDrawIndexed(PointerBuffer offsets, IntBuffer counts, IntBuffer baseVertices, int count) {
        int bytes = this.indexType == IndexType.INT ? 4 : 2;
        for (int k = 0; k < count; k++) {
            this.drawIndexed(
                counts.get(counts.position() + k), 1, (int) (offsets.get(offsets.position() + k) / bytes), baseVertices.get(baseVertices.position() + k), 0
            );
        }
    }

    private void indirect(int op, GpuBufferSlice commands, int count) {
        if (this.works) {
            op(op, count, 16);
            l(MetalBuffer.pointer(commands));
            l(commands.offset());
        }
    }

    @Override
    public void drawIndexedIndirect(GpuBufferSlice commands, int count) {
        this.indirect(Recorder.DRAW_INDEXED_INDIRECT, commands, count);
    }

    @Override
    public void draw(int count, int instances, int first, int firstInstance) {
        if (this.works) {
            op(Recorder.DRAW_FULL, instances, 16);
            i(first);
            i(count);
            i(firstInstance);
            i(0);
        }
    }

    @Override
    public void multiDraw(IntBuffer draws, int instances, int firstInstance, int count) {
        int at = draws.position();
        for (int k = 0; k < count; k++, at += 2) {
            this.draw(draws.get(at + 1), instances, draws.get(at), firstInstance);
        }
    }

    @Override
    public void multiDraw(IntBuffer firsts, IntBuffer counts, int count) {
        for (int k = 0; k < count; k++) {
            this.draw(counts.get(counts.position() + k), 1, firsts.get(firsts.position() + k), 0);
        }
    }

    @Override
    public void drawIndirect(GpuBufferSlice commands, int count) {
        this.indirect(Recorder.DRAW_INDIRECT, commands, count);
    }

    @Override
    public void writeTimestamp(GpuQueryPool pool, int index) {
        ((MetalQueryPool) pool).mark(index);
    }
}
