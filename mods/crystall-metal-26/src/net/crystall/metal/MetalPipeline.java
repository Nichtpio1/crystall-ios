package net.crystall.metal;

import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Optional;
import mc.BindGroupLayout;
import mc.BlendFunction;
import mc.ColorTargetState;
import mc.DepthStencilState;
import mc.PolygonMode;
import mc.ShaderType;
import org.jspecify.annotations.Nullable;
//#if 26.3
import java.util.HashMap;
import java.util.Map;
import mc.BackendRenderPipeline;
import mc.FrontendRenderPipeline;
import mc.RenderSystem;
import mc.PrimitiveTopology;
import mc.RenderPipeline;
import mc.VertexFormat;
import mc.VertexFormatElement;
//#if 26.4
import mc.CompiledRenderPipeline;
import mc.UniformType;
//#end
//#else
import com.mojang.blaze3d.preprocessor.GlslPreprocessor;
import mc.CompiledRenderPipeline;
import mc.PrimitiveTopology;
import mc.RenderPipeline;
import mc.ShaderSource;
import mc.UniformType;
import mc.VertexFormat;
import mc.VertexFormatElement;
//#end

/** Shaders and drawing state. The native side compiles them on other threads; drawing waits only for what it needs. */
//#if 26.3
final class MetalPipeline implements BackendRenderPipeline {
//#else
final class MetalPipeline implements CompiledRenderPipeline {
//#end
    private static final boolean CHECK = Boolean.getBoolean("crystall.metal.check");
    final long pointer;
    private boolean closed;

    private MetalPipeline(long pointer, String name) {
        this.pointer = pointer;
        if (CHECK && pointer != 0 && !CM.pipelineOk(pointer)) {
            CM.LOGGER.error("Pipeline {} does not work", name);
        }
    }

    public boolean isClosed() {
        return this.closed;
    }

    public boolean isValid() {
        return this.pointer != 0 && !this.closed;
    }

    public void close() {
        if (!this.closed) {
            this.closed = true;
            if (this.pointer != 0) {
                Recorder.delete(Recorder.PIPELINE_KIND, this.pointer);
            }
        }
    }

    private static int[] state(int mode, boolean cull, PolygonMode polygon, @Nullable DepthStencilState depth) {
        return new int[]{
            mode, cull ? 1 : 0, polygon == PolygonMode.WIREFRAME ? 1 : 0, depth != null ? 1 : 0,
            depth == null ? 7 : Formats.compare(depth.depthTest()), depth != null && depth.writeDepth() ? 1 : 0, 1
        };
    }

    private static int[] targets(List<ColorTargetState> states) {
        int[] r = new int[Math.max(1, states.size()) * 8];
        for (int i = 0; i < r.length / 8; i++) {
            ColorTargetState s = i < states.size() ? states.get(i) : null;
            Optional<BlendFunction> blend = s == null ? Optional.empty() : s.blendFunction();
            int m = s == null ? 0 : s.writeMask();
            r[i * 8] = (m & 1) << 3 | (m & 2) << 1 | (m & 4) >> 1 | (m & 8) >> 3;
            r[i * 8 + 2] = r[i * 8 + 4] = 1;
            if (blend.isPresent()) {
                BlendFunction b = blend.get();
                r[i * 8 + 1] = 1;
                r[i * 8 + 2] = Formats.factor(b.color().sourceFactor());
                r[i * 8 + 3] = Formats.factor(b.color().destFactor());
                r[i * 8 + 4] = Formats.factor(b.alpha().sourceFactor());
                r[i * 8 + 5] = Formats.factor(b.alpha().destFactor());
                r[i * 8 + 6] = Formats.op(b.color().op());
                r[i * 8 + 7] = Formats.op(b.alpha().op());
            }
        }
        return r;
    }

    private static float constant(@Nullable DepthStencilState d) {
        return d == null ? 0 : d.depthBiasConstant();
    }

    private static float slope(@Nullable DepthStencilState d) {
        return d == null ? 0 : d.depthBiasScaleFactor();
    }

    //#if 26.3
    //#if 26.4
    /** Pairs: the number of a binding, and which input of its step it reads */
    int[] inputs = {};

    static MetalPipeline create(CompiledRenderPipeline.CreateInfo info) {
    //#else
    static MetalPipeline create(BackendRenderPipeline.CreateInfo info) {
    //#end
        byte[] vertex = null, fragment = null;
        for (var s : info.shaders()) {
            //#if 26.4
            var module = s;
            //#else
            var module = s.module();
            //#end
            ByteBuffer code = module.spv().duplicate();
            byte[] bytes = new byte[code.remaining()];
            code.get(bytes);
            if (module.type() == ShaderType.VERTEX) {
                vertex = bytes;
            } else {
                fragment = bytes;
            }
        }
        var attributes = info.attribBindings();
        String[] names = new String[attributes.size()];
        int[] numbers = new int[names.length * 4];
        for (int i = 0; i < names.length; i++) {
            var a = attributes.get(i);
            names[i] = "";
            numbers[i * 4] = Formats.vertex(a.format());
            numbers[i * 4 + 1] = a.offset();
            numbers[i * 4 + 2] = a.bufferSlot();
            numbers[i * 4 + 3] = a.location();
        }
        int[] buffers = new int[8];
        for (var b : info.vertexBuffers()) {
            if (b.bufferSlot() >= 4) {
                throw new IllegalArgumentException("Too many vertex buffers in " + info.name());
            }
            buffers[b.bufferSlot() * 2] = b.stride();
            buffers[b.bufferSlot() * 2 + 1] = b.stepRate();
        }
        var uniforms = info.uniforms();
        //#if 26.4
        int most = uniforms.stream().mapToInt(u -> u.binding() + 1).max().orElse(0);
        String[] bindings = new String[most];
        int[] texel = new int[most];
        List<Integer> inputs = new ArrayList<>();
        Arrays.fill(bindings, "");
        for (var u : uniforms) {
            bindings[u.binding()] = "#" + u.binding();
            texel[u.binding()] = u.gpuFormat() == null ? 0 : Formats.pixel(u.gpuFormat());
            if (u.type() == UniformType.INPUT_ATTACHMENT) {
                inputs.addAll(List.of(u.binding(), u.inputAttachmentIndex()));
                texel[u.binding()] = 0;
            }
        }
        //#else
        String[] bindings = new String[uniforms.size()];
        int[] texel = new int[bindings.length];
        for (int i = 0; i < bindings.length; i++) {
            bindings[i] = "#" + i;
            texel[i] = uniforms.get(i).gpuFormat() == null ? 0 : Formats.pixel(uniforms.get(i).gpuFormat());
        }
        //#end
        DepthStencilState depth = info.depthStencilState();
        int[] targets = targets(info.colorTargetStates());
        MetalPipeline made = new MetalPipeline(CM.newPipelineFull(
            info.name(), "", "", vertex, fragment, state(Formats.mode(info.primitiveTopology()), info.cull(), info.polygonMode(), depth), constant(depth),
            slope(depth), names, numbers, buffers, bindings, texel, targets, new int[0]
        ), info.name());
        made.path = info.name().substring(info.name().indexOf(':') + 1).replace("pipeline/", "");
        made.origin = new Origin(info.primitiveTopology(), info.cull(), info.polygonMode(), depth, vertex, fragment, names, numbers, buffers, bindings, texel, targets, "", "");
        made.uniforms = new String[bindings.length];
        for (int i = 0; i < bindings.length; i++) {
            //#if 26.4
            int k = i;
            made.uniforms[i] = uniforms.stream().filter(u -> u.binding() == k).map(u -> u.name()).findFirst().orElse("");
            //#else
            made.uniforms[i] = uniforms.get(i).name();
            //#end
        }
        //#if 26.4
        made.inputs = inputs.stream().mapToInt(Integer::intValue).toArray();
        //#end
        return made;
    }

    // ---------------------------------------------------------------- for shader packs

    private String[] uniforms = {};
    /** The names of the bindings, by their number; and what packs call them, or -1 */
    int[] names, aliases;

    void name() {
        if (this.names == null) {
            this.names = new int[this.uniforms.length];
            this.aliases = new int[this.uniforms.length];
            for (int i = 0; i < this.names.length; i++) {
                String alias = ShaderRenderer.alias(this.uniforms[i]);
                this.names[i] = Recorder.name(this.uniforms[i]);
                this.aliases[i] = alias == null ? -1 : Recorder.name(alias);
            }
        }
    }

    private boolean searched;
    private static @Nullable Map<String, List<RenderPipeline>> known;

    //#if packs
    /** The one Minecraft draws a layer of the world with */
    static MetalPipeline of(net.minecraft.client.renderer.chunk.ChunkSectionLayer layer) {
        return of(layer.pipeline(false));
    }

    static MetalPipeline of(RenderPipeline p) {
        return (MetalPipeline) ((FrontendRenderPipeline) RenderSystem.getCompiledPipeline(p)).backendRenderPipeline();
    }

    /** The names of the vertex data are not passed on to a backend: look for the same pipeline in Minecraft. null: unknown or without vertices */
    @Nullable VertexFormat format() {
        if (!this.searched) {
            this.searched = true;
            if (known == null) {
                known = new HashMap<>();
                List<RenderPipeline> all = new ArrayList<>(net.minecraft.client.renderer.RenderPipelines.requiredPipelines());
                all.addAll(net.minecraft.client.renderer.RenderPipelines.optionalPipelines());
                // Some have the same name, those lists have only one of them
                for (var f : net.minecraft.client.renderer.RenderPipelines.class.getDeclaredFields()) {
                    try {
                        if (f.getType() == RenderPipeline.class) {
                            f.setAccessible(true);
                            all.add((RenderPipeline) f.get(null));
                        }
                    } catch (ReflectiveOperationException | RuntimeException e) {
                        CM.LOGGER.warn("Can't look at {}", f, e);
                    }
                }
                for (RenderPipeline p : all) {
                    if (p != null) {
                        known.computeIfAbsent(p.getLocation().getPath().replace("pipeline/", ""), k -> new ArrayList<>()).add(p);
                    }
                }
            }
            for (RenderPipeline p : known.getOrDefault(this.path, List.of())) {
                VertexFormat f = p.getVertexFormatBindings().isEmpty() ? null : p.getVertexFormatBinding(0);
                if (f != null && !f.getElements().isEmpty() && f.getVertexSize() == this.origin.buffers[0] && this.fits(f)) {
                    this.format = f;
                    break;
                }
            }
        }
        return this.format;
    }

    private boolean fits(VertexFormat f) {
        int[] n = this.origin.numbers;
        for (int i = 0; i < n.length; i += 4) {
            int at = i;
            if (n[i + 2] == 0 && f.getElements().stream().noneMatch(e -> Formats.vertex(e.format()) == n[at] && e.offset() == n[at + 1])) {
                return false;
            }
        }
        return true;
    }

    //#end
    //#else
    static MetalPipeline create(RenderPipeline p, ShaderSource shaders) {
        String name = p.getLocation().toString();
        String vertex = shaders.get(p.getVertexShader(), ShaderType.VERTEX), fragment = shaders.get(p.getFragmentShader(), ShaderType.FRAGMENT);
        if (vertex == null || fragment == null) {
            CM.LOGGER.error("Couldn't find the shaders of pipeline {}", name);
            return new MetalPipeline(0, name);
        }
        List<String> names = new ArrayList<>();
        List<Integer> numbers = new ArrayList<>();
        int[] buffers = new int[8];
        VertexFormat[] formats = p.getVertexFormatBindings();
        for (int slot = 0; slot < formats.length; slot++) {
            if (formats[slot] == null) {
                continue;
            }
            buffers[slot * 2] = formats[slot].getVertexSize();
            buffers[slot * 2 + 1] = formats[slot].getStepRate();
            for (VertexFormatElement e : formats[slot].getElements()) {
                names.add(e.name());
                numbers.addAll(List.of(Formats.vertex(e.format()), e.offset(), slot, -1));
            }
        }
        List<String> bindings = new ArrayList<>();
        List<Integer> texel = new ArrayList<>();
        for (BindGroupLayout.UniformDescription u : BindGroupLayout.flattenUniforms(p.getBindGroupLayouts())) {
            if (u.type() == UniformType.TEXEL_BUFFER) {
                bindings.add(u.name());
                texel.add(Formats.pixel(u.gpuFormat()));
            }
        }
        DepthStencilState depth = p.getDepthStencilState();
        Origin o = new Origin(
            p.getPrimitiveTopology(), p.isCull(), p.getPolygonMode(), depth, null, null, names.toArray(new String[0]), numbers.stream().mapToInt(Integer::intValue).toArray(),
            buffers, bindings.toArray(new String[0]), texel.stream().mapToInt(Integer::intValue).toArray(), targets(Arrays.asList(p.getColorTargetStates())),
            GlslPreprocessor.injectDefines(vertex, p.getShaderDefines()), GlslPreprocessor.injectDefines(fragment, p.getShaderDefines())
        );
        MetalPipeline made = new MetalPipeline(CM.newPipelineFull(
            name, o.vertexText, o.fragmentText, null, null, state(Formats.mode(o.mode), o.cull, o.polygon, depth), constant(depth), slope(depth), o.names, o.numbers,
            o.buffers, o.bindings, o.texel, o.targets, new int[0]
        ), name);
        made.origin = o;
        made.path = p.getLocation().getPath().replace("pipeline/", "");
        made.format = formats.length == 0 || formats[0] == null || formats[0].getElements().isEmpty() ? null : formats[0];
        return made;
    }

    static MetalPipeline of(net.minecraft.client.renderer.chunk.ChunkSectionLayer layer) {
        return of(layer.pipeline());
    }

    static MetalPipeline of(RenderPipeline p) {
        return MetalDevice.current.pipeline(p);
    }

    /** null: without vertices */
    @Nullable VertexFormat format() {
        return this.format;
    }
    //#end

    // ---------------------------------------------------------------- for shader packs, all versions

    /** Its name without "minecraft:pipeline/" */
    String path = "";
    private Origin origin;
    private @Nullable VertexFormat format;

    private record Origin(
        PrimitiveTopology mode, boolean cull, PolygonMode polygon, @Nullable DepthStencilState depth, byte[] vertex, byte[] fragment, String[] names, int[] numbers,
        int[] buffers, String[] bindings, int[] texel, int[] targets, String vertexText, String fragmentText
    ) {
    }

    //#if packs
    boolean quads() {
        return this.origin.mode == PrimitiveTopology.QUADS;
    }

    boolean lines() {
        return this.origin.mode == PrimitiveTopology.LINES;
    }

    boolean cull() {
        return this.origin.cull;
    }

    boolean writesDepth() {
        return this.origin.depth != null && this.origin.depth.writeDepth();
    }

    /** How it writes a color: mask, blend, factors for color and alpha */
    int[] target() {
        return Arrays.copyOf(this.origin.targets, 6);
    }

    /** With a pack the depth goes from 0 (near) to 1, in Minecraft the other way round */
    private int[] mirrored(int size) {
        int[] s = Arrays.copyOf(state(Formats.mode(this.origin.mode), this.origin.cull, this.origin.polygon, this.origin.depth), size);
        s[4] = switch (s[4]) {
            case 1 -> 4;
            case 4 -> 1;
            case 3 -> 6;
            case 6 -> 3;
            default -> s[4];
        };
        return s;
    }

    /** The drawing state of this pipeline with the shaders of a pack */
    long build(String label, String vertex, String fragment, int[] targets, int[] formats, boolean cull) {
        List<VertexFormatElement> elements = this.format().getElements();
        String[] names = new String[elements.size()];
        int[] attributes = new int[names.length * 2];
        for (int i = 0; i < names.length; i++) {
            names[i] = elements.get(i).name();
            attributes[i * 2] = Formats.vertex(elements.get(i).format());
            attributes[i * 2 + 1] = elements.get(i).offset();
        }
        int[] state = this.mirrored(9);
        state[1] = cull ? 1 : 0;
        state[6] = 0;
        state[7] = 1;
        state[8] = this.format().getVertexSize();
        return CM.newPipeline(
            label, vertex, fragment, state, -constant(this.origin.depth), -slope(this.origin.depth), names, attributes, new String[0], new int[0], targets, formats
        );
    }

    /** Minecraft's own shaders for the buffers of a pack: they draw into the first one only */
    long own(String label, int[] formats) {
        Origin o = this.origin;
        int[] state = this.mirrored(8);
        state[7] = 1;
        return CM.newPipelineFull(
            label, o.vertexText, o.fragmentText, o.vertex, o.fragment, state, -constant(o.depth), -slope(o.depth), o.names, o.numbers, o.buffers, o.bindings, o.texel,
            Arrays.copyOf(Arrays.copyOf(o.targets, 8), Math.max(1, formats.length) * 8), formats
        );
    }

    /** A triangle over the whole picture */
    static long fullscreen(String label, String vertex, String fragment, int[] targets, int[] formats) {
        return CM.newPipeline(
            label, vertex, fragment, new int[]{3, 0, 0, 0, 7, 0, 0, 0, 0}, 0, 0, new String[0], new int[0], new String[0], new int[0], targets, formats
        );
    }
    //#end
}
