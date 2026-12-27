package net.crystall.metal.fast;

import com.mojang.blaze3d.buffers.GpuBuffer;
import com.mojang.blaze3d.buffers.GpuBufferSlice;
import com.mojang.blaze3d.systems.RenderPass;
import com.mojang.blaze3d.systems.RenderSystem;
import com.mojang.blaze3d.textures.FilterMode;
import com.mojang.blaze3d.textures.GpuTextureView;
import com.mojang.blaze3d.vertex.VertexFormat;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.BitSet;
import java.util.EnumMap;
import java.util.List;
import java.util.OptionalDouble;
import java.util.OptionalInt;
import java.util.function.BiConsumer;
import net.crystall.metal.MetalDevice;
import net.crystall.metal.ShaderRenderer;
import net.minecraft.SharedConstants;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gl.Framebuffer;
import net.minecraft.client.gl.GpuSampler;
import net.minecraft.client.gl.MappableRingBuffer;
import net.minecraft.client.gl.RenderPipelines;
import net.minecraft.client.render.BlockRenderLayer;
import net.minecraft.client.render.BlockRenderLayerGroup;
import net.minecraft.client.render.SectionRenderState;
import net.minecraft.client.render.chunk.AbstractChunkRenderData;
import net.minecraft.client.render.chunk.Buffers;
import net.minecraft.client.render.chunk.ChunkBuilder;
import net.minecraft.client.texture.SpriteAtlasTexture;
import net.minecraft.util.Util;
import net.minecraft.util.math.BlockPos;
import org.joml.Matrix4fc;
import org.jspecify.annotations.Nullable;
import org.lwjgl.system.MemoryUtil;

/**
 * Minecraft makes a handful of objects for every piece of the world and every layer, in every frame. Here the lists are
 * kept, and what cannot be seen is left out: sides that face away, and pieces behind the fog.
 */
public final class FastDraw {
    private static final BlockRenderLayer[] LAYERS = BlockRenderLayer.values();
    private static final int BYTES = 96;
    private static final int RING = 3;

    /** One layer: which pieces have something in it */
    private static final class Layer {
        Buffers[] buffers = new Buffers[256];
        int[] slot = new int[256];
        int[] sides = new int[256];
        int count;

        void add(Buffers b, int at, int seen) {
            if (count == buffers.length) {
                buffers = Arrays.copyOf(buffers, count * 2);
                slot = Arrays.copyOf(slot, count * 2);
                sides = Arrays.copyOf(sides, count * 2);
            }
            buffers[count] = b;
            slot[count] = at;
            sides[count++] = seen;
        }
    }

    private static final Layer[] LISTS = new Layer[LAYERS.length];

    static {
        Arrays.setAll(LISTS, i -> new Layer());
    }

    private static @Nullable MappableRingBuffer uniforms;
    private static final GpuBufferSlice[][] SLICES = new GpuBufferSlice[RING][];
    @SuppressWarnings("unchecked")
    private static final BiConsumer<Object, RenderPass.UniformUploader>[][] PLACES = new BiConsumer[RING][];
    private static final ArrayList<RenderPass.RenderObject<Object>> CALLS = new ArrayList<>();
    private static final List<String> OWN = List.of("ChunkSection");
    /** As numbers: Matrix4f.getToAddress does not work with Java on Apple's chips */
    private static final float[] VIEW = new float[16];
    private static int ring, room, most;
    private static @Nullable SectionRenderState state;
    private static @Nullable GpuTextureView atlas;

    /** The fog of this frame: from here on nothing is seen */
    public static float fogEnd = Float.MAX_VALUE, fogEndFlat = Float.MAX_VALUE;
    /** For the tests: squares of the world, squares drawn, calls, and pieces behind the fog */
    public static long squares, drawn, calls, foggy, hidden;

    private FastDraw() {
    }

    public static SectionRenderState prepare(List<ChunkBuilder.BuiltChunk> chunks, Matrix4fc view, double x, double y, double z) {
        for (Layer list : LISTS) {
            // Nothing that is gone may stay alive in here
            Arrays.fill(list.buffers, 0, list.count, null);
            list.count = 0;
        }
        most = 0;
        atlas = MinecraftClient.getInstance().getTextureManager().getTexture(SpriteAtlasTexture.BLOCK_ATLAS_TEXTURE).getGlTextureView();
        int wide = atlas.getWidth(0), high = atlas.getHeight(0);
        int align = RenderSystem.getDevice().getUniformOffsetAlignment(), step = (BYTES + align - 1) / align * align;
        makeRoom(chunks.size(), step);
        view.get(VIEW);
        // Packs have their own fog, or none
        boolean fog = Fast.fog && !ShaderRenderer.isActive() && fogEnd < fogEndFlat;
        double far = (double) fogEnd * fogEnd;
        long now = Util.getMeasuringTimeMs();
        int slot = 0;
        try (GpuBuffer.MappedView mapped = RenderSystem.getDevice().createCommandEncoder().mapBuffer(uniforms.getBlocking(), false, true)) {
            long to = MemoryUtil.memAddress(mapped.data());
            for (int i = 0, n = chunks.size(); i < n; i++) {
                ChunkBuilder.BuiltChunk chunk = chunks.get(i);
                AbstractChunkRenderData data = chunk.getCurrentRenderData();
                if (!data.hasData()) {
                    continue;
                }
                BlockPos at = chunk.getOrigin();
                double cx = x - at.getX(), cy = y - at.getY(), cz = z - at.getZ();
                if (fog && away(cx) + away(cy) + away(cz) > far) {
                    foggy++;
                    continue;
                }
                boolean first = true;
                for (int k = 0; k < LAYERS.length; k++) {
                    Buffers b = data.getBuffersForLayer(LAYERS[k]);
                    if (b == null) {
                        continue;
                    }
                    if (first) {
                        first = false;
                        long p = to + (long) slot * step;
                        for (int f = 0; f < 16; f++) {
                            MemoryUtil.memPutFloat(p + f * 4L, VIEW[f]);
                        }
                        MemoryUtil.memPutFloat(p + 64, chunk.method_76298(now));
                        MemoryUtil.memPutInt(p + 72, wide);
                        MemoryUtil.memPutInt(p + 76, high);
                        MemoryUtil.memPutInt(p + 80, at.getX());
                        MemoryUtil.memPutInt(p + 84, at.getY());
                        MemoryUtil.memPutInt(p + 88, at.getZ());
                    }
                    if (b.getIndexBuffer() == null) {
                        most = Math.max(most, b.getIndexCount());
                    }
                    Faces faces = Fast.faces ? ((Faces.Holder) (Object) b).crystall$faces() : null;
                    LISTS[k].add(b, slot, faces == null ? -1 : faces.seen(cx, cy, cz));
                }
                if (!first) {
                    slot++;
                }
            }
        }
        state = new SectionRenderState(atlas, new EnumMap<>(BlockRenderLayer.class), 0, SLICES[ring]);
        return state;
    }

    /** How far the camera is outside of 0 to 16, squared */
    private static double away(double c) {
        double d = c < 0 ? -c : c > 16 ? c - 16 : 0;
        return d * d;
    }

    private static void makeRoom(int pieces, int step) {
        if (uniforms == null || pieces > room) {
            if (uniforms != null) {
                uniforms.close();
            }
            room = Math.max(512, pieces * 3 / 2);
            uniforms = new MappableRingBuffer(() -> "Crystall sections", GpuBuffer.USAGE_UNIFORM | GpuBuffer.USAGE_MAP_WRITE, room * step);
            ring = 0;
            Arrays.fill(SLICES, null);
        } else {
            uniforms.rotate();
            ring = (ring + 1) % RING;
        }
        if (SLICES[ring] == null) {
            GpuBuffer buffer = uniforms.getBlocking();
            GpuBufferSlice[] all = new GpuBufferSlice[room];
            Arrays.setAll(all, i -> buffer.slice((long) i * step, BYTES));
            SLICES[ring] = all;
            @SuppressWarnings("unchecked")
            BiConsumer<Object, RenderPass.UniformUploader>[] places = new BiConsumer[room];
            Arrays.setAll(places, i -> (nothing, to) -> to.upload("ChunkSection", all[i]));
            PLACES[ring] = places;
        }
    }

    public static boolean mine(SectionRenderState s) {
        return s == state;
    }

    public static void render(BlockRenderLayerGroup group, GpuSampler sampler) {
        MinecraftClient client = MinecraftClient.getInstance();
        RenderSystem.ShapeIndexBuffer shape = RenderSystem.getSequentialBuffer(VertexFormat.DrawMode.QUADS);
        GpuBuffer indices = most == 0 ? null : shape.getIndexBuffer(most);
        VertexFormat.IndexType type = most == 0 ? null : shape.getIndexType();
        boolean wires = SharedConstants.HOTKEYS && client.wireFrame;
        Framebuffer to = group.getFramebuffer();
        GpuBufferSlice[] slices = SLICES[ring];
        boolean metal = RenderSystem.getDevice() instanceof MetalDevice;
        try (RenderPass pass = RenderSystem.getDevice().createCommandEncoder().createRenderPass(
            () -> "Section layers for " + group.getName(), to.getColorAttachmentView(), OptionalInt.empty(), to.getDepthAttachmentView(), OptionalDouble.empty()
        )) {
            RenderSystem.bindDefaultUniforms(pass);
            pass.bindTexture("Sampler2", client.gameRenderer.getLightmapTextureManager().getGlTextureView(), RenderSystem.getSamplerCache().get(FilterMode.LINEAR));
            Faces.Draw draw = (first, count) -> {
                drawn += count;
                calls++;
                pass.drawIndexed(0, first * 6, count * 6, 1);
            };
            for (BlockRenderLayer layer : group.getLayers()) {
                Layer list = LISTS[layer.ordinal()];
                if (list.count == 0) {
                    continue;
                }
                pass.setPipeline(wires ? RenderPipelines.WIREFRAME : layer.getPipeline());
                pass.bindTexture("Sampler0", atlas, sampler);
                boolean back = layer == BlockRenderLayer.TRANSLUCENT;
                if (!metal) {
                    // OpenGL sets up everything anew for a single call, for a list only once
                    collect(list, back);
                    pass.drawMultipleIndexed(CALLS, indices, type, OWN, null);
                    CALLS.clear();
                    continue;
                }
                for (int i = 0, n = list.count; i < n; i++) {
                    int k = back ? n - 1 - i : i;
                    Buffers b = list.buffers[k];
                    pass.setUniform("ChunkSection", slices[list.slot[k]]);
                    pass.setVertexBuffer(0, b.getVertexBuffer());
                    if (b.getIndexBuffer() == null) {
                        pass.setIndexBuffer(indices, type);
                    } else {
                        pass.setIndexBuffer(b.getIndexBuffer(), b.getIndexType());
                    }
                    int all = b.getIndexCount() / 6;
                    squares += all;
                    Faces faces = list.sides[k] == -1 ? null : ((Faces.Holder) (Object) b).crystall$faces();
                    if (faces == null) {
                        draw.squares(0, all);
                    } else {
                        faces.draw(list.sides[k], draw);
                    }
                }
            }
        }
    }

    private static void collect(Layer list, boolean back) {
        BiConsumer<Object, RenderPass.UniformUploader>[] places = PLACES[ring];
        for (int i = 0, n = list.count; i < n; i++) {
            int k = back ? n - 1 - i : i;
            Buffers b = list.buffers[k];
            var place = places[list.slot[k]];
            int all = b.getIndexCount() / 6;
            squares += all;
            Faces.Draw draw = (first, count) -> {
                drawn += count;
                calls++;
                CALLS.add(new RenderPass.RenderObject<>(0, b.getVertexBuffer(), b.getIndexBuffer(), b.getIndexBuffer() == null ? null : b.getIndexType(), first * 6, count * 6, place));
            };
            Faces faces = list.sides[k] == -1 ? null : ((Faces.Holder) (Object) b).crystall$faces();
            if (faces == null) {
                draw.squares(0, all);
            } else {
                faces.draw(list.sides[k], draw);
            }
        }
    }

    // ---- which pieces of the world are seen, for the things in them

    private static final BitSet SEEN = new BitSet();
    private static boolean known;

    public static void seen(List<ChunkBuilder.BuiltChunk> chunks) {
        SEEN.clear();
        for (int i = 0, n = chunks.size(); i < n; i++) {
            SEEN.set(chunks.get(i).index);
        }
        known = true;
    }

    public static void unknown() {
        known = false;
    }

    public static boolean isSeen(int index) {
        return !known || SEEN.get(index);
    }
}
