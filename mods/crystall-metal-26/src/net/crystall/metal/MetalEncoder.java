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
import mc.GpuTextureView;
//#if 26.4
import mc.RenderPassLayout;
//#end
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

    private record Sent(MetalBuffer to, long at, byte[] data) {
    }

    private static final java.util.ArrayList<Sent> SENT = new java.util.ArrayList<>();
    private static int frames, copies;

    private static int draws, none, small, index, many;
    private static final java.util.HashMap<Object, java.util.HashMap<Long, Sent>> AT = new java.util.HashMap<>();
    private static final StringBuilder WHERE = new StringBuilder();

    /** Every draw of 28 byte vertices in a big buffer */
    static void draw(@Nullable GpuBufferSlice vertices, @Nullable GpuBuffer indices, boolean wide, int count, int first, int base) {
        if (frames % 40 != 39 || vertices == null || vertices.buffer().size() < 1 << 20) {
            return;
        }
        if (AT.isEmpty()) {
            for (Sent x : SENT) {
                AT.computeIfAbsent(x.to, k -> new java.util.HashMap<>()).put(x.at, x);
            }
        }
        draws++;
        Sent s = AT.getOrDefault(vertices.buffer(), new java.util.HashMap<>()).get(vertices.offset() + base * 28L);
        String what = null;
        if (s == null) {
            none++;
            what = "nothing sent";
        } else if (s.data.length / 28 * 6 / 4 != count) {
            small++;
            what = s.data.length / 28 + " corners sent";
        }
        if (indices != null && (first + (long) count) * (wide ? 4 : 2) > indices.size()) {
            index++;
        }
        if (what != null && many++ < 5) {
            WHERE.append(" [").append(what).append(": base ").append(base).append(" first ").append(first).append(" count ").append(count).append(wide ? " wide" : "").append(']');
        }
    }

    private record Piece(GpuBufferSlice vertices, GpuBuffer indices, boolean wide, int count, int first, int base, @Nullable GpuBufferSlice where, boolean pack) {
    }

    private static final java.util.ArrayList<Piece> PIECES = new java.util.ArrayList<>();

    static void piece(@Nullable GpuBufferSlice v, @Nullable GpuBuffer i, boolean wide, int count, int first, int base, @Nullable GpuBufferSlice where, boolean pack) {
        if (frames % 40 == 39 && v != null && i != null && v.buffer().size() >= 1 << 20) {
            PIECES.add(new Piece(v, i, wide, count, first, base, where, pack));
        }
    }

    /** What the graphics chip reads for them */
    private static void pieces() {
        int badIndex = 0, badCorner = 0, twice = 0, noWhere = 0, shown = 0;
        java.util.HashMap<String, Integer> seen = new java.util.HashMap<>();
        java.util.TreeMap<String, Integer> kinds = new java.util.TreeMap<>();
        StringBuilder text = new StringBuilder();
        for (Piece p : PIECES) {
            long at = CM.contents(((MetalBuffer) p.indices).pointer) + (long) p.first * (p.wide ? 4 : 2);
            int corners = p.count / 6 * 4, over = 0;
            for (int k = 0; k < p.count; k++) {
                int x = p.wide ? MemoryUtil.memGetInt(at + k * 4L) : MemoryUtil.memGetShort(at + k * 2L) & 65535;
                over += x < 0 || x >= corners ? 1 : 0;
            }
            long v = CM.contents(MetalBuffer.pointer(p.vertices)) + p.vertices.offset() + p.base * 28L;
            int out = 0;
            for (int k = 0; k < corners; k++) {
                for (int c = 0; c < 3; c++) {
                    float f = MemoryUtil.memGetFloat(v + k * 28L + c * 4);
                    out += f >= -2 && f <= 18 ? 0 : 1;
                }
            }
            String where = "none";
            if (p.where != null) {
                StringBuilder w = new StringBuilder();
                long u = CM.contents(MetalBuffer.pointer(p.where)) + p.where.offset();
                for (int k = 0; k < Math.min(p.where.length(), 32) / 4; k++) {
                    w.append(k == 0 ? "" : ",").append(MemoryUtil.memGetInt(u + k * 4L));
                }
                where = w.append(" @").append(p.where.offset()).append('+').append(p.where.length()).append(" of ").append(p.where.buffer().size()).toString();
            } else {
                noWhere++;
            }
            badIndex += over > 0 ? 1 : 0;
            badCorner += out > 0 ? 1 : 0;
            kinds.merge((p.pack ? "pack " : "") + (p.wide ? "wide" : "short") + " indices of " + p.indices.size() + (p.first > 0 ? " inside" : " start"), 1, Integer::sum);
            if ((over > 0 || out > 0) && shown++ < 5) {
                text.append(" [").append(over).append('/').append(p.count).append(" indices too big, ").append(out).append(" corners outside, base ").append(p.base).append(", ").append(where).append(']');
            }
            if (seen.size() < 4) {
                text.append(" {").append(where).append('}');
            }
            seen.merge(where, 1, Integer::sum);
        }
        for (int n : seen.values()) {
            twice += n > 4 ? 1 : 0;
        }
        System.out.println("[Driver] far pieces " + System.getProperty("cm.check") + ": " + PIECES.size() + " drawn, " + seen.size() + " places, " + twice + " places more than 4 times, " + noWhere
            + " without place, " + badIndex + " bad indices, " + badCorner + " bad corners, " + kinds + text);
        PIECES.clear();
    }

    private static void check(GpuBufferSlice source, GpuBufferSlice target) {
        copies++;
        MetalBuffer to = (MetalBuffer) target.buffer();
        byte[] d = new byte[(int) source.length()];
        MemoryUtil.memByteBuffer(CM.contents(MetalBuffer.pointer(source)) + source.offset(), d.length).get(d);
        long at = target.offset();
        SENT.removeIf(s -> s.to.isClosed() || s.to == to && s.at < at + d.length && at < s.at + s.data.length);
        SENT.add(new Sent(to, at, d));
    }

    private static void compare() {
        if ("plainwait".equals(System.getProperty("cm.check"))) {
            Recorder.finish();
        }
        if (++frames % 40 != 0 || SENT.isEmpty()) {
            return;
        }
        Recorder.finish();
        pieces();
        int bad = 0;
        StringBuilder where = new StringBuilder();
        for (Sent s : SENT) {
            if (s.to.isClosed()) {
                continue;
            }
            byte[] d = new byte[s.data.length];
            MemoryUtil.memByteBuffer(CM.contents(s.to.pointer) + s.at, d.length).get(d);
            int k = java.util.Arrays.mismatch(d, s.data);
            if (k >= 0) {
                int n = 0;
                for (int i = 0; i < d.length; i++) {
                    n += d[i] == s.data[i] ? 0 : 1;
                }
                if (bad++ < 4) {
                    where.append(" [size ").append(d.length).append(" first ").append(k).append(" bytes ").append(n).append(" of ").append(s.to.size()).append(']');
                }
            }
        }
        System.out.println("[Driver] far check " + System.getProperty("cm.check") + ": " + copies + " copies, " + SENT.size() + " there, " + bad + " wrong" + where);
        System.out.println("[Driver] far draws " + System.getProperty("cm.check") + ": " + draws + ", " + none + " of nothing sent, " + small + " of another length, " + index + " past the indices" + WHERE);
        draws = none = small = index = many = 0;
        WHERE.setLength(0);
        AT.clear();
    }

    /** The end of a frame */
    @Override
    public void submit() {
        compare();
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

    /** keep: another step of the same pass, what is bound stays */
    private static void begin(
        boolean keep, RenderPass.@Nullable RenderArea area, @Nullable GpuTextureView depth, @Nullable Double clearDepth, @Nullable GpuTextureView[] colors, @Nullable Vector4fc[] clear
    ) {
        op(Recorder.BEGIN_PASS, colors.length, 40 + colors.length * 32);
        l(depth == null ? 0 : ((MetalTextureView) depth).pointer);
        i(clearDepth != null ? 1 : 0);
        i(keep ? 1 : 0);
        d(clearDepth == null ? 1 : clearDepth);
        i(area == null ? 0 : area.x());
        i(area == null ? 0 : area.y());
        i(area == null ? 1 << 20 : area.width());
        i(area == null ? 1 << 20 : area.height());
        for (int k = 0; k < colors.length; k++) {
            l(colors[k] == null ? 0 : ((MetalTextureView) colors[k]).pointer);
            i(clear[k] != null ? 1 : 0);
            i(0);
            color(clear[k] == null ? NOTHING : clear[k]);
        }
    }

    //#if 26.3
    /** The world with a shader pack: its buffers take the place of the main picture. Its depth goes the other way round. */
    private static boolean pack(@Nullable GpuTextureView[] colors, @Nullable GpuTextureView depth, @Nullable Double clearDepth) {
        if (colors.length == 0 || colors[0] == null || !ShaderRenderer.redirects(colors[0])) {
            return false;
        }
        if (depth != null && clearDepth != null) {
            clear(null, NOTHING, depth.texture(), 1 - clearDepth);
        }
        ShaderRenderer.beginPass(depth);
        return true;
    }
    //#end

    //#if 26.4
    @Override
    public RenderPassBackend createRenderPass(RenderPassDescriptor descriptor) {
        MetalPass pass = new MetalPass(this.device);
        pass.descriptor = descriptor;
        pass.pack = beginStep(descriptor, 0);
        return pass;
    }

    static @Nullable GpuTextureView view(RenderPassDescriptor descriptor, int attachment) {
        RenderPassDescriptor.Attachment a = attachment < 0 || attachment >= descriptor.attachments().size() ? null : descriptor.attachments().get(attachment);
        return a == null ? null : a.textureView();
    }

    /** A picture is cleared by the first step that draws into it */
    private static RenderPassDescriptor.Attachment.@Nullable ClearValue clearFor(RenderPassDescriptor descriptor, int attachment, int step) {
        if (view(descriptor, attachment) == null) {
            return null;
        }
        for (int k = 0; k < step; k++) {
            RenderPassLayout.Subpass s = descriptor.layout().subpass(k);
            if (s.depthStencilAttachment() == attachment || s.colorAttachments().contains((byte) attachment)) {
                return null;
            }
        }
        return descriptor.attachments().get(attachment).clearValue();
    }

    static boolean beginStep(RenderPassDescriptor descriptor, int step) {
        RenderPassLayout.Subpass s = descriptor.layout().subpass(step);
        int n = s.colorAttachments().size(), depth = s.depthStencilAttachment();
        GpuTextureView[] colors = new GpuTextureView[n];
        Vector4fc[] clear = new Vector4fc[n];
        for (int k = 0; k < n; k++) {
            int a = s.colorAttachments().getByte(k);
            RenderPassDescriptor.Attachment.ClearValue c = clearFor(descriptor, a, step);
            colors[k] = view(descriptor, a);
            clear[k] = c == null ? null : c.color();
        }
        RenderPassDescriptor.Attachment.ClearValue c = clearFor(descriptor, depth, step);
        Double clearDepth = c == null ? null : (Double) (double) c.depth();
        if (pack(colors, view(descriptor, depth), clearDepth)) {
            return true;
        }
        begin(step > 0, descriptor.renderArea(), view(descriptor, depth), clearDepth, colors, clear);
        return false;
    }
    //#else
    @Override
    public RenderPassBackend createRenderPass(RenderPassDescriptor descriptor) {
        List<RenderPassDescriptor.Attachment<Optional<Vector4fc>>> attachments = descriptor.colorAttachments();
        RenderPassDescriptor.Attachment<OptionalDouble> depth = descriptor.depthAttachment();
        //#if 26.3
        RenderPass.RenderArea area = descriptor.renderArea();
        //#else
        RenderPass.RenderArea area = descriptor.renderArea;
        //#end
        GpuTextureView[] colors = new GpuTextureView[attachments.size()];
        Vector4fc[] clear = new Vector4fc[colors.length];
        for (int k = 0; k < colors.length; k++) {
            RenderPassDescriptor.Attachment<Optional<Vector4fc>> c = attachments.get(k);
            colors[k] = c == null ? null : c.textureView();
            clear[k] = c == null ? null : c.clearValue().orElse(null);
        }
        GpuTextureView depthView = depth == null ? null : depth.textureView();
        Double clearDepth = depth == null || depth.clearValue().isEmpty() ? null : (Double) depth.clearValue().getAsDouble();
        MetalPass pass = new MetalPass(this.device);
        //#if 26.3
        pass.pack = pack(colors, depthView, clearDepth);
        if (pass.pack) {
            return pass;
        }
        //#end
        begin(false, area, depthView, clearDepth, colors, clear);
        return pass;
    }
    //#end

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
        //#if 26.3
        if (ShaderRenderer.redirects(color)) {
            // The pack's buffers are cleared already
            clear(null, NOTHING, depth, 1 - z);
            return;
        }
        //#end
        clear(color, value, depth, z);
    }

    //#if 26.4
    @Override
    public void clearStencilTexture(GpuTexture texture, byte value) {
        // The depth pictures have no stencil part here
    }
    //#else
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
    //#end

    @Override
    public void clearDepthTexture(GpuTexture depth, double z) {
        //#if 26.3
        if (ShaderRenderer.drawing() && depth == net.minecraft.client.Minecraft.getInstance().gameRenderer.mainRenderTarget().getDepthTexture()) {
            z = 1 - z;
        }
        //#end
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
        {
            MetalBuffer to = (MetalBuffer) target.buffer();
            byte[] d = new byte[size];
            data.duplicate().get(d);
            long at = target.offset();
            SENT.removeIf(s -> s.to.isClosed() || s.to == to && s.at < at + d.length && at < s.at + s.data.length);
            SENT.add(new Sent(to, at, d));
        }
        Recorder.upload(size);
        MemoryUtil.memCopy(MemoryUtil.memAddress(data), Recorder.upAddress, size);
        copy(Recorder.WRITE_BUFFER, MetalBuffer.pointer(target), target.offset(), Recorder.upBuffer, Recorder.upOffset, size);
        Recorder.uploaded();
    }

    @Override
    public void copyToBuffer(GpuBufferSlice source, GpuBufferSlice target) {
        copy(Recorder.COPY_BUFFER, MetalBuffer.pointer(target), target.offset(), MetalBuffer.pointer(source), source.offset(), source.length());
        check(source, target);
        if ("slowcopy".equals(System.getProperty("cm.check"))) {
            Recorder.finish();
        }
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

    //#if 26.4
    @Override
    public void copyTextureToBuffer(GpuTexture source, GpuBuffer target, long offset, int mip, int x, int y, int width, int height) {
        copyOut(source, target, offset, mip, x, y, width, height);
    }
    //#else
    @Override
    public void copyTextureToBuffer(GpuTexture source, GpuBuffer target, long offset, Runnable done, int mip) {
        this.copyTextureToBuffer(source, target, offset, done, mip, 0, 0, source.getWidth(mip), source.getHeight(mip));
    }

    @Override
    public void copyTextureToBuffer(GpuTexture source, GpuBuffer target, long offset, Runnable done, int mip, int x, int y, int width, int height) {
        copyOut(source, target, offset, mip, x, y, width, height);
        this.waiting.add(new Waiting(Recorder.serial(), done));
    }
    //#end

    private static void copyOut(GpuTexture source, GpuBuffer target, long offset, int mip, int x, int y, int width, int height) {
        op(Recorder.TEXTURE_TO_BUFFER, mip, 40);
        l(((MetalTexture) source).pointer);
        l(((MetalBuffer) target).pointer);
        l(offset);
        i(x);
        i(y);
        i(width);
        i(height);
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
                if (nanos < 0) {
                    // Minecraft's "forever". While the world is built it uploads several times in one frame and then writes to
                    // the same memory again: what was asked for so far has to be done by then, even in the middle of a frame.
                    return Recorder.await(serial, nanos);
                }
                // Not Recorder.await: only to look, that would end the frame in the middle
                return serial < Recorder.serial() && (CM.done() >= serial || nanos != 0 && CM.await(serial, nanos));
            }
        };
    }

    @Override
    public void writeTimestamp(GpuQueryPool pool, int index) {
        ((MetalQueryPool) pool).mark(index);
    }
}
