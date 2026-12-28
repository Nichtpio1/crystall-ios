package net.crystall.metal;

import com.mojang.blaze3d.buffers.GpuBuffer;
import com.mojang.blaze3d.buffers.GpuBufferSlice;
import com.mojang.blaze3d.pipeline.BlendFunction;
import com.mojang.blaze3d.pipeline.RenderPipeline;
import com.mojang.blaze3d.systems.RenderSystem;
import com.mojang.blaze3d.textures.GpuTexture;
import com.mojang.blaze3d.textures.GpuTextureView;
import com.mojang.blaze3d.textures.TextureFormat;
import com.mojang.blaze3d.vertex.VertexFormat;
import com.mojang.blaze3d.vertex.VertexFormatElement;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.IdentityHashMap;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Random;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import net.crystall.metal.fast.Faces;
import net.crystall.metal.fast.Fast;
import net.crystall.metal.shaders.BlockIds;
import net.crystall.metal.shaders.Frame;
import net.crystall.metal.shaders.RawTexture;
import net.crystall.metal.shaders.ShaderPack;
import net.crystall.metal.shaders.Transformer;
import net.crystall.metal.shaders.UniformBlock;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gl.Framebuffer;
import net.minecraft.client.render.BlockRenderLayer;
import net.minecraft.client.render.chunk.Buffers;
import net.minecraft.client.render.chunk.ChunkBuilder;
import net.minecraft.client.texture.NativeImage;
import net.minecraft.util.math.BlockPos;
import org.jspecify.annotations.Nullable;
import org.lwjgl.system.MemoryUtil;

import static net.crystall.metal.Recorder.i;
import static net.crystall.metal.Recorder.l;
import static net.crystall.metal.Recorder.op;

/**
 * Draws the world with a shader pack. Minecraft keeps drawing as always; what it draws into the main
 * picture goes to the pack's buffers instead, with the pack's shaders. Before that comes the shadow map,
 * in between and after it the passes over the whole picture.
 */
public final class ShaderRenderer {
    private static final int COLORS = 16;
    private static final int SHADOW_COLORS = 2;

    /** What is being drawn; decides the programs and the attachments. */
    enum Phase {
        OFF, OPAQUE, HAND, TRANSLUCENT, SHADOW, SHADOW_ENTITIES
    }

    private static @Nullable ShaderRenderer active;
    private static Phase phase = Phase.OFF;

    private final ShaderPack pack;
    private final String folder;
    private final UniformBlock block = new UniformBlock();
    private final Transformer transformer = new Transformer(this.block);
    private final Frame frame;
    public final BlockIds blocks;
    public final boolean oldLighting;

    private record Code(String name, Transformer.Source vertex, Transformer.Source fragment, int[] buffers) {
    }

    /** A pass over the whole picture */
    private static final class Pass {
        String name;
        Code code;
        Transformer.Result result;
        int[] targets;
        final Set<Integer> mipmaps = new HashSet<>();
        final Map<Integer, Boolean> flips = new HashMap<>();
        long pipeline;
        /** Targets it covers completely, one bit each: the old picture does not have to be loaded. The second ones get an alpha of 1. */
        int whole, wholeOne;
        /** Compute shaders that run before it. A pass can also be nothing but these. */
        final List<Compute> computes = new ArrayList<>();
    }

    private static final class Compute {
        String name;
        Transformer.Source source;
        Transformer.Result result;
        long pipeline;
        /** How many groups run; relative: for the size of the picture */
        final double[] groups = {1, 1, 1};
        boolean relative;
        final int[] local = {1, 1};
    }

    private static final class Buffer {
        int format = 70;
        boolean alpha = true, clear = true, mips, used;
        float[] clearColor;
        double width, height;
        boolean absolute;
        final MetalTextureRef[] sides = new MetalTextureRef[2];
        int side;
        boolean fresh = true;
        /** No pass writes it, so it needs no second side */
        boolean single;
        /** Compute shaders write into it */
        boolean image;
    }

    /** A texture in a format Minecraft does not know */
    private record MetalTextureRef(long texture, long view, int width, int height, int mips) {
        /** More bits for the use of a texture, see newTexture in crystall_metal.mm */
        static final int VOLUME = 32, WRITTEN = 64;

        static MetalTextureRef create(int format, int width, int height, int mips, String label) {
            return create(format, width, height, 1, mips, GpuTexture.USAGE_RENDER_ATTACHMENT, label);
        }

        static MetalTextureRef create(int format, int width, int height, int depth, int mips, int usage, String label) {
            long t = CM.newTexture(format, width, height, depth, mips, usage | GpuTexture.USAGE_TEXTURE_BINDING, label);
            if (t == 0) {
                throw new IllegalStateException("No memory for " + label + " (" + width + "x" + height + ")");
            }
            return new MetalTextureRef(t, CM.newView(t, 0, mips), width, height, mips);
        }

        void delete() {
            Recorder.delete(Recorder.VIEW, this.view);
            Recorder.delete(Recorder.TEXTURE_KIND, this.texture);
        }
    }

    private final Buffer[] colors = new Buffer[COLORS];
    private final Map<String, Code> codes = new HashMap<>();
    private final Map<RenderPipeline, long[]>[] pipelines = newMaps();
    private int[] opaqueSet, translucentSet;
    private final List<Pass> prepare = new ArrayList<>(), deferred = new ArrayList<>(), composite = new ArrayList<>();
    private @Nullable Pass last;
    private final Map<String, String> settings = new HashMap<>();

    // shadow
    private final boolean shadows;
    private int shadowSize = 1024;
    private final MetalTextureRef[] shadowDepth = new MetalTextureRef[2];
    private final MetalTextureRef[] shadowColor = new MetalTextureRef[SHADOW_COLORS];
    private int[] shadowTargets = new int[0];
    /** "crystall.glass=apart": glass has a map of its own, half as large, instead of a copy of the whole one with the glass on top */
    private boolean glassApart;
    private boolean drawsGlass;
    /** Which depth stands for "without translucent things": the same one when there are none */
    private int shadowSolid;
    private boolean usesDepth1, usesDepth2, usesShadow1, usesCenter;
    private final long[] shadowPipelines = new long[BlockRenderLayer.values().length];
    private @Nullable MetalBuffer sections;
    private long[] sectionPositions = new long[0];

    private int width, height;
    /** The picture on the screen, when the world is drawn smaller than it (Upscale). The pack may put it together in full size. */
    public static @Nullable Framebuffer larger;
    /** Buffers in the size of that picture: "crystall.large=colortex1" in shaders.properties */
    private int[] large = new int[0];
    private int largeWidth, largeHeight;
    private MetalTextureRef depth1, depth2;
    private final MetalBuffer uniforms;
    private final int uniformSlot;
    private int uniformAt;
    private final MetalBuffer depthReadback = new MetalBuffer(GpuBuffer.USAGE_MAP_READ | GpuBuffer.USAGE_COPY_DST, 16);
    private final long nearest, linear, linearMips, repeat, repeatNearest, compare;

    private record Extra(MetalTextureRef texture, long sampler) {
    }

    private final Map<String, Extra> custom = new HashMap<>();
    private final Map<String, Map<String, Extra>> customByStage = new HashMap<>();
    private final MetalTextureRef noise, flatNormal, black;

    @SuppressWarnings("unchecked")
    private static Map<RenderPipeline, long[]>[] newMaps() {
        Map<RenderPipeline, long[]>[] m = new Map[Phase.values().length];
        for (int n = 0; n < m.length; n++) {
            m[n] = new IdentityHashMap<>();
        }
        return m;
    }

    // ---------------------------------------------------------------- which pack

    private static long crispSampler;

    /** Sharp pixels up close, smooth between the mipmap levels far away. */
    static long crisp() {
        if (crispSampler == 0) {
            crispSampler = CM.newSampler(true, true, false, false, 1, -1, false);
        }
        return crispSampler;
    }

    public static boolean isActive() {
        return active != null;
    }

    private static final org.joml.Vector4f FOG_COLOR = new org.joml.Vector4f(0, 0, 0, 1);

    /** The color of the fog in this frame. */
    public static org.joml.Vector4f fogColor(org.joml.Vector4f to) {
        return to.set(FOG_COLOR.x, FOG_COLOR.y, FOG_COLOR.z, 1);
    }

    public static @Nullable ShaderRenderer current() {
        return active;
    }

    /** Whether the world is being drawn with a pack right now */
    public static boolean drawing() {
        return phase != Phase.OFF;
    }

    public static void unload() {
        ShaderRenderer r = active;
        active = null;
        phase = Phase.OFF;
        if (r != null) {
            r.delete();
        }
    }

    /** @throws RuntimeException with a text for the player when the pack can't be used */
    public static void load(ShaderPack pack, String dimension) {
        unload();
        ShaderRenderer r = new ShaderRenderer(pack, dimension);
        String broken = r.broken();
        if (broken != null) {
            r.delete();
            throw new IllegalStateException("it needs something Crystall " + CM.API + " can't do yet (" + broken + ")");
        }
        active = r;
    }

    /** The first pass over the whole picture that can't be drawn: without one of them the picture stays black. */
    private @Nullable String broken() {
        for (List<Pass> passes : List.of(this.prepare, this.deferred, this.composite, List.of(this.last))) {
            for (Pass p : passes) {
                for (Compute c : p.computes) {
                    if (!CM.pipelineOk(c.pipeline)) {
                        return c.name;
                    }
                }
                if (p.pipeline != 0 && !CM.pipelineOk(p.pipeline)) {
                    return p.name;
                }
            }
        }
        return null;
    }

    // ---------------------------------------------------------------- loading

    private static final Pattern FORMAT = Pattern.compile("\\b(\\w+)Format\\s*=\\s*(\\w+)");
    private static final Pattern SETTING = Pattern.compile("\\bconst\\s+(?:int|float|bool|vec4)\\s+(\\w+)\\s*=\\s*([^;]+);");
    private static final Pattern DRAWBUFFERS = Pattern.compile("DRAWBUFFERS\\s*:\\s*([0-9A-Fa-f]+)");
    private static final Pattern RENDERTARGETS = Pattern.compile("RENDERTARGETS\\s*:\\s*([0-9, ]+)");

    private ShaderRenderer(ShaderPack pack, String dimension) {
        this.pack = pack;
        this.folder = pack.folder(dimension);
        this.blocks = new BlockIds(pack);
        this.oldLighting = "true".equals(pack.properties.get("oldLighting"));
        for (int n = 0; n < COLORS; n++) {
            this.colors[n] = new Buffer();
        }
        this.colors[1].clearColor = new float[]{1, 1, 1, 1};
        this.nearest = CM.newSampler(true, true, false, false, 1, 0, false);
        this.linear = CM.newSampler(true, true, true, true, 1, 0, false);
        this.linearMips = CM.newSampler(true, true, true, true, 1, -1, false);
        this.repeat = CM.newSampler(false, false, true, true, 1, -1, false);
        this.repeatNearest = CM.newSampler(false, false, false, false, 1, 0, false);
        this.compare = CM.newSampler(true, true, true, true, 1, 0, true);

        // All programs: their comments and constants configure the buffers
        List<String> gbuffers = new ArrayList<>();
        for (String n : PARENTS.keySet()) {
            if (this.code(n) != null) {
                gbuffers.add(n);
            }
        }
        this.shadows = this.code("shadow") != null;
        this.passes("prepare", this.prepare);
        this.passes("deferred", this.deferred);
        this.passes("composite", this.composite);
        this.last = this.pass("final");
        if (this.prepare.isEmpty() && this.deferred.isEmpty() && this.composite.isEmpty() && this.last == null && gbuffers.isEmpty()) {
            throw new IllegalStateException("It has no shaders for this dimension");
        }
        for (Code c : this.codes.values()) {
            if (c != null) {
                this.configure(c.vertex);
                this.configure(c.fragment);
            }
        }
        this.eachCompute(c -> {
            this.configure(c.source);
            Matcher m = Pattern.compile("\\bcolorimg(\\d+)\\b").matcher(c.source.code());
            while (m.find()) {
                int n = Integer.parseInt(m.group(1));
                if (n < COLORS) {
                    this.colors[n].image = this.colors[n].used = true;
                }
            }
        });

        Set<Integer> opaque = new LinkedHashSet<>();
        Set<Integer> translucent = new LinkedHashSet<>();
        opaque.add(0);
        translucent.add(0);
        boolean first = false;
        for (String n : gbuffers) {
            if (n.startsWith("shadow")) {
                continue;
            }
            for (int b : this.code(n).buffers) {
                first |= b == 0;
                boolean late = n.contains("water") || n.contains("translucent") || n.contains("weather") || n.contains("clouds") || n.contains("particles");
                if (!late) {
                    opaque.add(b);
                }
                if (late || !n.contains("terrain") && !n.contains("sky") && !n.contains("hand") && !n.contains("block")) {
                    translucent.add(b);
                }
            }
        }
        // Every buffer the glass is drawn into is read from memory and written back. A pack can say which ones it needs
        String needed = this.pack.properties.get("crystall.translucent");
        if (needed != null) {
            translucent.clear();
            Arrays.stream(needed.strip().split("\\s+")).mapToInt(ShaderRenderer::color).filter(n -> n >= 0).forEach(translucent::add);
        }
        this.opaqueSet = limit(opaque, first);
        this.translucentSet = limit(translucent, first);
        for (int n : this.opaqueSet) {
            this.colors[n].used = true;
        }
        for (int n : this.translucentSet) {
            this.colors[n].used = true;
        }
        for (List<Pass> l : List.of(this.prepare, this.deferred, this.composite)) {
            for (Pass p : l) {
                for (int b : p.targets) {
                    this.colors[b].used = true;
                }
                for (int b : p.mipmaps) {
                    this.colors[b].mips = true;
                }
            }
        }
        for (int n = 0; n < COLORS; n++) {
            this.colors[n].single = true;
        }
        for (List<Pass> l : List.of(this.prepare, this.deferred, this.composite)) {
            for (Pass p : l) {
                for (int b : p.targets) {
                    this.colors[b].single = false;
                }
                p.flips.keySet().forEach(b -> this.colors[b].single = false);
            }
        }
        this.usesCenter = this.pack.properties.values().stream().anyMatch(v -> v.contains("centerDepthSmooth"));
        for (Map.Entry<String, Code> e : this.codes.entrySet()) {
            if (e.getValue() == null) {
                continue;
            }
            this.usesCenter |= readsCenter(e.getValue().vertex) || readsCenter(e.getValue().fragment);
            String text = e.getValue().vertex.code() + e.getValue().fragment.code();
            this.usesShadow1 |= text.contains("shadowtex1");
            this.usesDepth2 |= text.contains("depthtex2");
            this.usesDepth1 |= text.contains("depthtex1") || e.getKey().startsWith("gbuffers_") && (text.contains("depthtex0") || text.contains("gdepthtex"));
        }
        this.eachCompute(c -> {
            this.usesCenter |= readsCenter(c.source);
            this.usesShadow1 |= c.source.code().contains("shadowtex1");
            this.usesDepth2 |= c.source.code().contains("depthtex2");
            this.usesDepth1 |= c.source.code().contains("depthtex1");
        });
        if (this.last != null) {
            for (int b : this.last.mipmaps) {
                this.colors[b].mips = true;
            }
        } else {
            this.last = this.builtinFinal();
        }

        // Translate everything first, so that the uniform block is complete, then hand it to Metal
        this.customUniforms();
        for (List<Pass> l : List.of(this.prepare, this.deferred, this.composite, List.of(this.last))) {
            for (Pass p : l) {
                if (p.code != null) {
                    p.result = this.transformer.transform(p.code.vertex, p.code.fragment, Transformer.Kind.FULLSCREEN, null, false, false, null);
                }
            }
        }
        this.eachCompute(c -> c.result = this.transformer.transform(c.source));
        for (String n : gbuffers) {
            this.collectUniforms(this.code(n));
        }
        this.frame = new Frame(pack, this.block, this.settings);

        this.noise = noise(this.number("noiseTextureResolution", 256));
        this.flatNormal = single(0xFFFF7F7F);
        this.black = single(0);
        this.loadCustomTextures();
        // Only what the passes at the end write, and only when they are on
        this.large = Arrays.stream(this.pack.properties.getOrDefault("crystall.large", "").strip().split("\\s+")).mapToInt(ShaderRenderer::color)
            .filter(n -> n >= 0 && index(this.opaqueSet, n) < 0 && index(this.translucentSet, n) < 0 && this.composite.stream().anyMatch(p -> p.targets != null && index(p.targets, n) >= 0)).toArray();
        if (this.shadows) {
            this.createShadows();
        }
        this.uniformSlot = this.block.size() + 255 & ~255;
        this.uniforms = new MetalBuffer(GpuBuffer.USAGE_UNIFORM | GpuBuffer.USAGE_MAP_WRITE, this.uniformSlot * 5L);
        for (List<Pass> l : List.of(this.prepare, this.deferred, this.composite)) {
            for (Pass p : l) {
                if (p.code != null) {
                    p.pipeline = this.compile(p);
                }
            }
        }
        this.eachCompute(c -> c.pipeline = CM.newCompute(c.name, this.transformer.assemble(c.result)));
        String[] text = this.transformer.assemble(this.last.result, o -> o == 0 ? 0 : -1);
        this.last.pipeline = MetalPipeline.fullscreen("final", text[0], text[1], new int[]{15, 0, 1, 0, 1, 0}, new int[]{70});
        this.last.whole = covers(this.last) && this.last.result.outputs.contains(0) ? 1 : 0;
        CM.LOGGER.info("Shader pack {}: {} programs, buffers {} then {}, {} passes", pack.name, gbuffers.size(), Arrays.toString(this.opaqueSet),
            Arrays.toString(this.translucentSet), this.prepare.size() + this.deferred.size() + this.composite.size() + 1);
    }

    /** Whether it does more than declare it */
    private static boolean readsCenter(Transformer.Source s) {
        String t = s.code();
        int at = t.indexOf("centerDepthSmooth");
        return at >= 0 && t.indexOf("centerDepthSmooth", at + 1) >= 0;
    }

    private static int[] limit(Set<Integer> s, boolean first) {
        if (s.size() > 8 && !first) {
            s.remove(0); // no program of the pack draws into it
        }
        int[] r = s.stream().mapToInt(Integer::intValue).sorted().toArray();
        if (r.length > 8) {
            CM.LOGGER.warn("The pack draws into {} buffers at once, 8 are possible", r.length);
            r = Arrays.copyOf(r, 8);
        }
        return r;
    }

    /** Which program stands in for one the pack does not have */
    private static final Map<String, String> PARENTS = new LinkedHashMap<>();

    static {
        String[] p = {
            "basic", "", "textured", "basic", "textured_lit", "textured", "skybasic", "basic", "skytextured", "textured", "clouds", "textured",
            "terrain", "textured_lit", "terrain_solid", "terrain", "terrain_cutout", "terrain", "damagedblock", "terrain", "block", "terrain",
            "block_translucent", "block", "beaconbeam", "textured", "item", "textured_lit", "entities", "textured_lit",
            "entities_translucent", "entities", "entities_glowing", "entities", "lightning", "entities", "armor_glint", "textured", "spidereyes", "textured",
            "hand", "textured_lit", "hand_water", "hand", "weather", "textured_lit", "water", "terrain", "line", "basic", "particles", "textured_lit",
            "particles_translucent", "particles"
        };
        for (int n = 0; n < p.length; n += 2) {
            PARENTS.put("gbuffers_" + p[n], p[n + 1].isEmpty() ? "" : "gbuffers_" + p[n + 1]);
        }
        PARENTS.put("shadow", "");
        PARENTS.put("shadow_solid", "shadow");
        PARENTS.put("shadow_cutout", "shadow");
        PARENTS.put("shadow_water", "shadow");
        PARENTS.put("shadow_entities", "shadow");
    }

    private static final String DEFAULT_VERTEX = """
        #version 120
        varying vec2 texcoord;
        void main() { gl_Position = ftransform(); texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy; }
        """;

    private @Nullable Code code(String name) {
        if (this.codes.containsKey(name)) {
            return this.codes.get(name);
        }
        Code c = null;
        String path = this.folder + name;
        boolean on = !"false".equals(this.enabled(name));
        if (on && (this.pack.exists(path + ".fsh") || this.pack.exists(path + ".vsh"))) {
            Transformer.Source f = this.pack.shader(path + ".fsh");
            Transformer.Source v = this.pack.shader(path + ".vsh");
            if (f != null) {
                c = new Code(name, v == null ? new Transformer.Source(DEFAULT_VERTEX.substring(DEFAULT_VERTEX.indexOf('\n')), "", 120) : v, f, buffers(f));
            }
        }
        this.codes.put(name, c);
        return c;
    }

    private @Nullable String enabled(String name) {
        String v = this.pack.properties.get("program." + this.folder + name + ".enabled");
        if (v == null) {
            v = this.pack.properties.get("program." + name + ".enabled");
        }
        return v == null ? null : String.valueOf(this.pack.test(v));
    }

    /** The program for a name, or what stands in for it */
    private @Nullable Code resolve(String name) {
        while (!name.isEmpty()) {
            Code c = this.code(name);
            if (c != null) {
                return c;
            }
            name = PARENTS.getOrDefault(name, "");
        }
        return null;
    }

    private static int[] buffers(Transformer.Source f) {
        String text = f.comments();
        int at = -1;
        int[] r = null;
        Matcher m = DRAWBUFFERS.matcher(text);
        while (m.find()) {
            at = m.start();
            r = m.group(1).chars().map(c -> Character.digit(c, 16)).toArray();
        }
        m = RENDERTARGETS.matcher(text);
        while (m.find()) {
            if (m.start() > at) {
                r = Arrays.stream(m.group(1).split(",")).map(String::strip).filter(s -> !s.isEmpty()).mapToInt(Integer::parseInt).filter(n -> n < COLORS).toArray();
            }
        }
        return r == null ? new int[]{0} : r;
    }

    private void eachCompute(java.util.function.Consumer<Compute> what) {
        for (List<Pass> l : List.of(this.prepare, this.deferred, this.composite, this.last == null ? List.<Pass>of() : List.of(this.last))) {
            for (Pass p : l) {
                p.computes.forEach(what);
            }
        }
    }

    /** The settings a pack has put into a comment, like Photon: they count too, unless each line is switched off with slashes. */
    private static String settingsIn(String comments) {
        StringBuilder r = new StringBuilder("\n");
        comments.lines().map(String::strip).filter(l -> l.startsWith("const ")).forEach(l -> r.append(l).append('\n'));
        return r.toString();
    }

    private void configure(Transformer.Source s) {
        {
            for (String text : new String[]{s.comments(), s.code()}) {
                Matcher m = FORMAT.matcher(text);
                while (m.find()) {
                    int n = color(m.group(1));
                    Integer f = FORMATS.get(m.group(2));
                    if (n >= 0 && f != null) {
                        this.colors[n].format = f;
                        this.colors[n].alpha = !(m.group(2).startsWith("RGB") && !m.group(2).startsWith("RGBA") && !m.group(2).contains("_A"));
                    } else if (n >= 0) {
                        CM.LOGGER.warn("Unknown format {} for colortex{}", m.group(2), n);
                    }
                }
            }
            Matcher m = SETTING.matcher(s.code() + settingsIn(s.comments()));
            while (m.find()) {
                String k = m.group(1);
                String v = m.group(2).strip();
                this.settings.put(k, v);
                if (k.endsWith("ClearColor") && color(k.substring(0, k.length() - 10)) >= 0) {
                    String[] p = v.replaceAll("^\\w+\\s*\\(|\\)$", "").split(",");
                    float[] r = new float[4];
                    try {
                        for (int n = 0; n < 4; n++) {
                            r[n] = Float.parseFloat(p[Math.min(n, p.length - 1)].strip().replaceAll("[fF]$", ""));
                        }
                        this.colors[color(k.substring(0, k.length() - 10))].clearColor = r;
                    } catch (NumberFormatException e) {
                        CM.LOGGER.warn("Can't read {} = {}", k, v);
                    }
                } else if (k.endsWith("Clear") && color(k.substring(0, k.length() - 5)) >= 0) {
                    this.colors[color(k.substring(0, k.length() - 5))].clear = !v.equals("false");
                }
            }
        }
    }

    private static int color(String name) {
        if (name.startsWith("colortex")) {
            try {
                int n = Integer.parseInt(name.substring(8));
                return n < COLORS ? n : -1;
            } catch (NumberFormatException e) {
                return -1;
            }
        }
        return switch (name) {
            case "gcolor" -> 0;
            case "gdepth" -> 1;
            case "gnormal" -> 2;
            case "composite" -> 3;
            case "gaux1" -> 4;
            case "gaux2" -> 5;
            case "gaux3" -> 6;
            case "gaux4" -> 7;
            default -> -1;
        };
    }

    /** MTLPixelFormat */
    private static final Map<String, Integer> FORMATS = new HashMap<>();

    static {
        Object[] f = {
            "R8", 10, "RG8", 30, "RGB8", 70, "RGBA8", 70, "R8_SNORM", 12, "RG8_SNORM", 32, "RGB8_SNORM", 72, "RGBA8_SNORM", 72, "R16", 20, "RG16", 60,
            "RGB16", 110, "RGBA16", 110, "R16_SNORM", 22, "RG16_SNORM", 62, "RGB16_SNORM", 112, "RGBA16_SNORM", 112, "R16F", 25, "RG16F", 65,
            "RGB16F", 115, "RGBA16F", 115, "R32F", 55, "RG32F", 105, "RGB32F", 125, "RGBA32F", 125, "R11F_G11F_B10F", 92, "RGB9_E5", 93, "RGB10_A2", 90,
            "RGB5_A1", 70, "RGBA4", 70, "RGBA2", 70, "R3_G3_B2", 70, "RGB565", 70, "RGBA", 70, "RGB", 70, "R8I", 14, "R8UI", 13, "RG8I", 34, "RG8UI", 33,
            "RGBA8I", 74, "RGBA8UI", 73, "R16I", 24, "R16UI", 23, "RG16I", 64, "RG16UI", 63, "RGBA16I", 114, "RGBA16UI", 113, "R32I", 54, "R32UI", 53,
            "RG32I", 104, "RG32UI", 103, "RGBA32I", 124, "RGBA32UI", 123
        };
        for (int n = 0; n < f.length; n += 2) {
            FORMATS.put((String) f[n], (Integer) f[n + 1]);
        }
    }

    private static boolean whole(int format) {
        return format == 13 || format == 14 || format == 23 || format == 24 || format == 33 || format == 34 || format == 53 || format == 54 || format == 63
            || format == 64 || format == 73 || format == 74 || format == 103 || format == 104 || format == 113 || format == 114 || format == 123 || format == 124;
    }

    private int number(String key, int standard) {
        try {
            return (int) Float.parseFloat(this.settings.getOrDefault(key, String.valueOf(standard)));
        } catch (NumberFormatException e) {
            return standard;
        }
    }

    private void passes(String stage, List<Pass> list) {
        for (int n = 0; n < 100; n++) {
            Pass p = this.pass(n == 0 ? stage : stage + n);
            if (p != null) {
                list.add(p);
            }
        }
    }

    private @Nullable Pass pass(String name) {
        Code c = this.code(name);
        Pass p = new Pass();
        this.computes(name, p.computes);
        if (c == null && (p.computes.isEmpty() || name.equals("final"))) {
            return null;
        }
        p.name = name;
        p.targets = new int[0];
        if (c == null) {
            return p;
        }
        p.code = c;
        p.targets = Arrays.stream(c.buffers).distinct().limit(8).toArray();
        Matcher m = Pattern.compile("const\\s+bool\\s+(\\w+)MipmapEnabled\\s*=\\s*true").matcher(c.fragment.code() + settingsIn(c.fragment.comments()) + c.vertex.code() + settingsIn(c.vertex.comments()));
        while (m.find()) {
            if (color(m.group(1)) >= 0) {
                p.mipmaps.add(color(m.group(1)));
            }
        }
        for (int n = 0; n < COLORS; n++) {
            String f = this.pack.properties.get("flip." + name + ".colortex" + n);
            if (f != null) {
                p.flips.put(n, f.equals("true"));
            }
        }
        return p;
    }

    private static final Pattern GROUPS = Pattern.compile("\\b(workGroups|workGroupsRender)\\s*=\\s*[iu]?vec[23]\\s*\\(([^)]*)\\)");
    private static final Pattern LOCAL = Pattern.compile("\\blocal_size_([xy])\\s*=\\s*(\\d+)");

    /** "deferred4.csh", "deferred4_a.csh" to "deferred4_z.csh" */
    private void computes(String name, List<Compute> to) {
        for (int k = 0; k <= 26; k++) {
            String n = k == 0 ? name : name + "_" + (char) ('a' + k - 1);
            if (!this.pack.exists(this.folder + n + ".csh") || "false".equals(this.enabled(n))) {
                continue;
            }
            Compute c = new Compute();
            c.name = n;
            c.source = this.pack.shader(this.folder + n + ".csh");
            Matcher m = LOCAL.matcher(c.source.code());
            while (m.find()) {
                c.local[m.group(1).equals("x") ? 0 : 1] = Integer.parseInt(m.group(2));
            }
            m = GROUPS.matcher(c.source.code());
            while (m.find()) {
                c.relative = m.group(1).equals("workGroupsRender");
                String[] v = m.group(2).split(",");
                for (int i = 0; i < Math.min(3, v.length); i++) {
                    c.groups[i] = Double.parseDouble(v[i].strip().replaceAll("[uUfF]$", ""));
                }
            }
            to.add(c);
        }
    }

    private Pass builtinFinal() {
        Pass p = new Pass();
        p.name = "final";
        p.code = new Code("final", new Transformer.Source(DEFAULT_VERTEX.substring(DEFAULT_VERTEX.indexOf('\n')), "", 120),
            new Transformer.Source("varying vec2 texcoord; uniform sampler2D colortex0; void main() { gl_FragData[0] = vec4(texture2D(colortex0, texcoord).rgb, 1.0); }", "", 120),
            new int[]{0});
        p.targets = new int[]{0};
        return p;
    }

    private void collectUniforms(Code c) {
        // Only registers the uniforms of the program; the text is made again for every vertex format
        this.transformer.transform(c.vertex, c.fragment, Transformer.Kind.ENTITY,
            new Transformer.Vertices(Set.of(), 0, Map.of(), false), false, false, null);
    }

    private void customUniforms() {
        for (String k : this.pack.properties.keySet()) {
            String[] p = k.split("\\.");
            if (p.length == 3 && p[0].equals("uniform")) {
                this.block.member(p[1], p[2], "");
            }
        }
    }

    private long compile(Pass p) {
        int[] formats = new int[p.targets.length];
        int[] targets = new int[p.targets.length * 6];
        for (int n = 0; n < formats.length; n++) {
            formats[n] = this.colors[p.targets[n]].format;
            System.arraycopy(new int[]{this.colors[p.targets[n]].alpha ? 15 : 14, 0, 1, 0, 1, 0}, 0, targets, n * 6, 6);
        }
        this.blend(p.name, p.targets, targets);
        if (covers(p)) {
            for (int n = 0; n < p.targets.length; n++) {
                int b = p.targets[n];
                boolean written = p.result.outputs.stream().anyMatch(o -> o < p.code.buffers.length && p.code.buffers[o] == b);
                if (written && targets[n * 6 + 1] == 0) {
                    if (this.colors[b].alpha) {
                        p.whole |= 1 << n;
                    } else {
                        p.wholeOne |= 1 << n;
                    }
                }
            }
        }
        String[] text = this.transformer.assemble(p.result, o -> o < p.code.buffers.length ? index(p.targets, p.code.buffers[o]) : -1);
        return MetalPipeline.fullscreen(p.name, text[0], text[1], targets, formats);
    }

    private static final Set<String> FULL = Set.of("ftransform()", "gl_ModelViewProjectionMatrix*gl_Vertex", "gl_ProjectionMatrix*gl_ModelViewMatrix*gl_Vertex",
        "vec4(gl_Vertex.xy*2.0-1.0,0.0,1.0)", "vec4(gl_Vertex.xy*2.0-1.0,0.0,1.0).xyzw");
    private static final Pattern POSITION = Pattern.compile("\\bgl_Position\\b\\s*(?:=([^;=]+);)?");

    /** Whether a pass certainly draws every pixel. Some packs draw into a corner only or leave pixels out. */
    private static boolean covers(Pass p) {
        if (p.code.fragment.code().contains("discard")) {
            return false;
        }
        Matcher m = POSITION.matcher(p.code.vertex.code());
        return m.find() && m.group(1) != null && FULL.contains(m.group(1).replaceAll("\\s", "")) && !m.find();
    }

    private static int index(int[] a, int v) {
        for (int n = 0; n < a.length; n++) {
            if (a[n] == v) {
                return n;
            }
        }
        return -1;
    }

    private static final List<String> FACTORS = List.of("ZERO", "ONE", "SRC_COLOR", "ONE_MINUS_SRC_COLOR", "SRC_ALPHA", "ONE_MINUS_SRC_ALPHA", "DST_COLOR",
        "ONE_MINUS_DST_COLOR", "DST_ALPHA", "ONE_MINUS_DST_ALPHA", "SRC_ALPHA_SATURATE");

    /** "blend.program=..." and "blend.program.colortexN=..." */
    private void blend(String program, int[] set, int[] targets) {
        for (int n = 0; n < set.length; n++) {
            String v = this.pack.properties.getOrDefault("blend." + program + ".colortex" + set[n], this.pack.properties.get("blend." + program));
            if (v == null) {
                continue;
            }
            String[] f = v.strip().split("\\s+");
            if (v.strip().equals("off")) {
                targets[n * 6 + 1] = 0;
            } else if (f.length >= 2) {
                targets[n * 6 + 1] = 1;
                for (int k = 0; k < 4; k++) {
                    int x = FACTORS.indexOf(f[Math.min(k, f.length == 2 ? k % 2 : f.length - 1)]);
                    targets[n * 6 + 2 + k] = Math.max(0, x);
                }
            }
        }
    }

    // ---------------------------------------------------------------- textures

    private static MetalTextureRef upload(NativeImage image, String label) {
        MetalTextureRef t = MetalTextureRef.create(70, image.getWidth(), image.getHeight(), 1, label);
        int row = image.getWidth() * 4;
        Recorder.upload((long) row * image.getHeight());
        MemoryUtil.memCopy(image.imageId(), Recorder.upAddress, (long) row * image.getHeight());
        op(Recorder.WRITE_TEXTURE, 0, 48);
        l(t.texture);
        l(Recorder.upBuffer);
        l(Recorder.upOffset);
        i(0);
        i(0);
        i(image.getWidth());
        i(image.getHeight());
        l(row);
        Recorder.uploaded();
        return t;
    }

    private static MetalTextureRef upload(RawTexture r, String label) {
        MetalTextureRef t = MetalTextureRef.create(r.format(), r.width(), r.height(), r.depth(), 1, r.volume() ? MetalTextureRef.VOLUME : 0, label);
        int size = r.data().remaining();
        Recorder.upload(size);
        MemoryUtil.memByteBuffer(Recorder.upAddress, size).put(r.data());
        op(Recorder.WRITE_TEXTURE, 0, 48);
        l(t.texture);
        l(Recorder.upBuffer);
        l(Recorder.upOffset);
        i(0);
        i(0);
        i(r.width());
        i(r.height());
        l((long) r.width() * r.pixel());
        Recorder.uploaded();
        return t;
    }

    /** @param abgr the color as it lies in memory */
    private static MetalTextureRef single(int abgr) {
        try (NativeImage n = new NativeImage(1, 1, false)) {
            MemoryUtil.memPutInt(n.imageId(), abgr);
            return upload(n, "color");
        }
    }

    private static MetalTextureRef noise(int size) {
        try (NativeImage n = new NativeImage(size, size, false)) {
            Random r = new Random(0);
            for (int k = 0; k < size * size; k++) {
                MemoryUtil.memPutInt(n.imageId() + k * 4L, r.nextInt());
            }
            return upload(n, "noise");
        }
    }

    private void loadCustomTextures() {
        for (Map.Entry<String, String> e : this.pack.properties.entrySet()) {
            String k = e.getKey();
            String[] p = k.split("\\.");
            String stage = null;
            String name;
            if (k.equals("texture.noise")) {
                name = "noisetex";
            } else if ((p.length == 3 || p.length == 4 && p[3].matches("\\d+")) && p[0].equals("texture")) {
                stage = p[1];
                name = p[2];
            } else if (p.length == 2 && p[0].equals("customTexture")) {
                name = p[1];
            } else {
                continue;
            }
            String[] v = e.getValue().split("\\s+");
            String file = v[0];
            if (file.contains(":")) {
                CM.LOGGER.warn("Texture {} = {} is not supported yet", k, e.getValue());
                continue;
            }
            // Two pictures for the same name, one flat and one a volume: "colortex6" and "colortex6.1"
            try (InputStream in = this.pack.open(file)) {
                boolean raw = v.length > 1;
                boolean smooth = raw;
                boolean clamp = raw;
                if (this.pack.exists(file + ".mcmeta")) {
                    try (InputStream meta = this.pack.open(file + ".mcmeta")) {
                        String t = new String(meta.readAllBytes(), java.nio.charset.StandardCharsets.UTF_8).replaceAll("\\s", "");
                        smooth = t.contains("\"blur\":true");
                        clamp = t.contains("\"clamp\":true");
                    }
                }
                MetalTextureRef picture;
                if (raw) {
                    RawTexture r = RawTexture.read(v, in.readAllBytes(), FORMATS);
                    picture = upload(r, file);
                    if (r.volume()) {
                        // Shaders call volumes by another name, see Transformer
                        int n = color(name);
                        name = "cm_3d_" + (n >= 0 ? "colortex" + n : name);
                    }
                } else {
                    try (NativeImage image = NativeImage.read(in)) {
                        picture = upload(image, file);
                    }
                }
                Extra x = new Extra(picture, clamp ? smooth ? this.linear : this.nearest : smooth ? this.repeat : this.repeatNearest);
                if (stage == null) {
                    this.custom.put(name, x);
                } else {
                    int n = color(name);
                    this.customByStage.computeIfAbsent(stage, s -> new HashMap<>()).put(n >= 0 ? "colortex" + n : name, x);
                }
            } catch (Exception ex) {
                CM.LOGGER.warn("Can't load the texture {} of {}", file, this.pack.name, ex);
            }
        }
    }

    /** Whether the pack makes the full size out of a smaller world by itself, better than enlarging the finished picture */
    public static boolean enlarges() {
        return active != null && active.large.length > 0;
    }

    private void resize(int w, int h, int lw, int lh) {
        if (this.width == w && this.height == h && this.largeWidth == lw && this.largeHeight == lh) {
            return;
        }
        this.width = w;
        this.height = h;
        this.largeWidth = lw;
        this.largeHeight = lh;
        this.deleteBuffers();
        for (int n = 0; n < COLORS; n++) {
            Buffer b = this.colors[n];
            if (!b.used) {
                continue;
            }
            int bw = w;
            int bh = h;
            String size = this.pack.properties.get("size.buffer.colortex" + n);
            if (size != null && index(this.opaqueSet, n) < 0 && index(this.translucentSet, n) < 0) {
                String[] p = size.strip().split("\\s+");
                if (p.length == 2) {
                    bw = Math.max(1, (int) (p[0].contains(".") ? Double.parseDouble(p[0]) * w : Integer.parseInt(p[0])));
                    bh = Math.max(1, (int) (p[1].contains(".") ? Double.parseDouble(p[1]) * h : Integer.parseInt(p[1])));
                }
            }
            if (index(this.large, n) >= 0) {
                bw = lw;
                bh = lh;
            }
            int mips = b.mips && !whole(b.format) ? 32 - Integer.numberOfLeadingZeros(Math.max(bw, bh)) : 1;
            int usage = GpuTexture.USAGE_RENDER_ATTACHMENT | (b.image ? MetalTextureRef.WRITTEN : 0);
            b.sides[0] = MetalTextureRef.create(b.format, bw, bh, 1, mips, usage, "colortex" + n);
            b.sides[1] = b.single ? b.sides[0] : MetalTextureRef.create(b.format, bw, bh, 1, mips, usage, "colortex" + n);
            b.fresh = true;
        }
        this.depth1 = MetalTextureRef.create(252, w, h, 1, "depthtex1");
        this.depth2 = MetalTextureRef.create(252, w, h, 1, "depthtex2");
    }

    private void deleteBuffers() {
        for (Buffer b : this.colors) {
            if (b.sides[0] != null) {
                b.sides[0].delete();
                if (b.sides[1] != b.sides[0]) {
                    b.sides[1].delete();
                }
                b.sides[0] = b.sides[1] = null;
            }
        }
        if (this.depth1 != null) {
            this.depth1.delete();
            this.depth2.delete();
            this.depth1 = this.depth2 = null;
        }
    }

    private void delete() {
        this.deleteBuffers();
        for (Map<RenderPipeline, long[]> m : this.pipelines) {
            m.values().forEach(p -> deletePipeline(p[0]));
        }
        for (List<Pass> l : List.of(this.prepare, this.deferred, this.composite, List.of(this.last))) {
            l.forEach(p -> deletePipeline(p.pipeline));
        }
        this.eachCompute(c -> deletePipeline(c.pipeline));
        for (long p : this.shadowPipelines) {
            deletePipeline(p);
        }
        List<MetalTextureRef> t = new ArrayList<>(List.of(this.noise, this.flatNormal, this.black));
        this.custom.values().forEach(x -> t.add(x.texture));
        this.customByStage.values().forEach(m -> m.values().forEach(x -> t.add(x.texture)));
        t.addAll(Arrays.asList(this.shadowDepth));
        t.addAll(Arrays.asList(this.shadowColor));
        for (MetalTextureRef r : t) {
            if (r != null) {
                r.delete();
            }
        }
        for (long s : new long[]{this.nearest, this.linear, this.linearMips, this.repeat, this.repeatNearest, this.compare}) {
            Recorder.delete(Recorder.SAMPLER, s);
        }
        this.uniforms.close();
        this.depthReadback.close();
        if (this.sections != null) {
            this.sections.close();
        }
        try {
            this.pack.close();
        } catch (java.io.IOException e) {
            CM.LOGGER.warn("Closing {}", this.pack.name, e);
        }
    }

    private static void deletePipeline(long p) {
        if (p != 0) {
            Recorder.delete(Recorder.PIPELINE_KIND, p);
        }
    }

    // ---------------------------------------------------------------- a frame

    /** Everything about the frame is known, nothing is drawn yet. */
    public static void begin(Frame.Input in, ChunkBuilder.BuiltChunk @Nullable [] chunks) {
        ShaderRenderer r = active;
        if (r == null) {
            return;
        }
        FOG_COLOR.set(in.fogColor());
        Framebuffer main = MinecraftClient.getInstance().getFramebuffer();
        Framebuffer whole = r.large.length > 0 && larger != null ? larger : main;
        r.resize(main.textureWidth, main.textureHeight, whole.textureWidth, whole.textureHeight);
        float center = MemoryUtil.memGetFloat(CM.contents(r.depthReadback.pointer));
        r.block.begin();
        boolean shadow = r.frame.fill(in, r.width, r.height, center, r.shadows && chunks != null);
        r.block.set("crystallLarge", r.largeWidth, r.largeHeight);
        r.writeUniforms();
        if (shadow) {
            phase = Phase.SHADOW;
            r.drawShadows(chunks, in);
        }
        for (int n = 0; n < COLORS; n++) {
            Buffer b = r.colors[n];
            if (!b.used || !b.clear && !b.fresh) {
                continue;
            }
            float[] c = b.clearColor != null ? b.clearColor : n == 0 ? new float[]{in.fogColor().x(), in.fogColor().y(), in.fogColor().z(), 1} : new float[]{0, 0, 0, b.alpha ? 0 : 1};
            // Without this the other side would show an old frame where nothing is drawn
            for (int s = 0; s < (b.single ? 1 : 2); s++) {
                op(Recorder.CLEAR_FLOAT, 0, 24);
                l(b.sides[s].texture);
                for (int k = 0; k < 4; k++) {
                    i(Float.floatToRawIntBits(c[k]));
                }
            }
            b.fresh = false;
        }
        r.run(r.prepare, "prepare");
        phase = Phase.OPAQUE;
    }

    private void writeUniforms() {
        this.uniformAt = (this.uniformAt + 1) % 5;
        MemoryUtil.memCopy(MemoryUtil.memAddress0(this.block.data()), CM.contents(this.uniforms.pointer) + (long) this.uniformAt * this.uniformSlot, this.block.size());
    }

    public static void hand(boolean on) {
        if (phase == Phase.OPAQUE || phase == Phase.HAND) {
            if (on && active != null && active.usesDepth2) {
                active.copyDepth(active.depth2);
            }
            phase = on ? Phase.HAND : Phase.OPAQUE;
        }
    }

    /** All solid things are drawn. */
    public static void beforeTranslucent() {
        ShaderRenderer r = active;
        if (r == null || phase != Phase.OPAQUE) {
            return;
        }
        if (r.usesDepth1) {
            r.copyDepth(r.depth1);
        }
        r.run(r.deferred, "deferred");
        phase = Phase.TRANSLUCENT;
    }

    /** The world is complete: the last passes, then the picture goes where Minecraft expects it. */
    public static void end() {
        ShaderRenderer r = active;
        if (r == null || phase == Phase.OFF) {
            return;
        }
        beforeTranslucent();
        phase = Phase.OFF;
        r.run(r.composite, "composite");
        Framebuffer main = MinecraftClient.getInstance().getFramebuffer();
        r.mipmaps(r.last);
        r.compute(r.last, "composite", ((MetalTextureView) main.getDepthAttachmentView()).pointer);
        op(Recorder.BEGIN_MULTI, 1 | r.last.whole << 8, 16);
        l(0);
        l(((MetalTextureView) (r.large.length > 0 && larger != null ? larger : main).getColorAttachmentView()).pointer);
        r.bind("composite", new int[0], ((MetalTextureView) main.getDepthAttachmentView()).pointer, r.last.mipmaps);
        drawFull(r.last.pipeline);
        Recorder.passEnded();
        if (!r.usesCenter) {
            return;
        }
        // The distance in the middle of the picture, for focus effects; a few frames old when it is read
        op(Recorder.TEXTURE_TO_BUFFER, 0, 40);
        l(((MetalTexture) main.getDepthAttachment()).pointer);
        l(r.depthReadback.pointer);
        l(0);
        i(r.width / 2);
        i(r.height / 2);
        i(1);
        i(1);
    }

    private void copyDepth(MetalTextureRef target) {
        Framebuffer main = MinecraftClient.getInstance().getFramebuffer();
        copy(((MetalTexture) main.getDepthAttachment()).pointer, target.texture, this.width, this.height);
    }

    private static void copy(long from, long to, int w, int h) {
        op(Recorder.TEXTURE_TO_TEXTURE, 0, 40);
        l(from);
        l(to);
        i(0);
        i(0);
        i(0);
        i(0);
        i(w);
        i(h);
    }

    private static void drawFull(long pipeline) {
        op(Recorder.PIPELINE, 0, 8);
        l(pipeline);
        op(Recorder.DRAW, 1, 8);
        i(0);
        i(3);
    }

    private void mipmaps(Pass p) {
        for (int n : p.mipmaps) {
            Buffer b = this.colors[n];
            if (b.used && b.sides[0].mips > 1) {
                op(Recorder.MIPS, 0, 8);
                l(b.sides[b.side].texture);
            }
        }
    }

    private void run(List<Pass> passes, String stage) {
        long depth = ((MetalTextureView) MinecraftClient.getInstance().getFramebuffer().getDepthAttachmentView()).pointer;
        for (Pass p : passes) {
            this.mipmaps(p);
            this.compute(p, stage, depth);
            if (p.code == null) {
                continue;
            }
            boolean same = true; // targets of different sizes are only covered in part
            for (int n : p.targets) {
                same &= this.colors[n].sides[0].width == this.colors[p.targets[0]].sides[0].width
                    && this.colors[n].sides[0].height == this.colors[p.targets[0]].sides[0].height;
            }
            op(Recorder.BEGIN_MULTI, p.targets.length | (same ? p.whole << 8 | p.wholeOne << 16 : 0), 8 + 8 * p.targets.length);
            l(0);
            for (int n : p.targets) {
                l(this.colors[n].sides[1 - this.colors[n].side].view);
            }
            this.bind(stage, new int[0], depth, p.mipmaps);
            drawFull(p.pipeline);
            Recorder.passEnded();
            for (int n = 0; n < COLORS; n++) {
                boolean written = index(p.targets, n) >= 0;
                if (p.flips.getOrDefault(n, written)) {
                    this.colors[n].side ^= 1;
                }
            }
        }
    }

    private void compute(Pass p, String stage, long depth) {
        for (Compute c : p.computes) {
            op(Recorder.BEGIN_MULTI, 0, 8);
            l(0);
            this.bind(stage, new int[0], depth, p.mipmaps);
            for (int n = 0; n < COLORS; n++) {
                if (this.colors[n].image) {
                    texture("colorimg" + n, this.colors[n].sides[this.colors[n].side].view, this.nearest);
                }
            }
            op(Recorder.PIPELINE, 0, 8);
            l(c.pipeline);
            op(Recorder.DISPATCH, 0, 16);
            i(c.relative ? (int) Math.ceil(Math.ceil(this.width * c.groups[0]) / c.local[0]) : (int) c.groups[0]);
            i(c.relative ? (int) Math.ceil(Math.ceil(this.height * c.groups[1]) / c.local[1]) : (int) c.groups[1]);
            i(c.relative ? 1 : (int) c.groups[2]);
            i(0);
            Recorder.passEnded();
        }
    }

    private static void texture(String name, long view, long sampler) {
        op(Recorder.TEXTURE, Recorder.name(name), 16);
        l(view);
        l(sampler);
    }

    /** Gives a pass all textures and uniforms of the pack; shaders take what they know. */
    private void bind(String stage, int[] attached, long depth, Set<Integer> mipmaps) {
        op(Recorder.UNIFORM, Recorder.name("CrystallUniforms"), 16);
        l(this.uniforms.pointer);
        l((long) this.uniformAt * this.uniformSlot);
        for (int n = 0; n < COLORS; n++) {
            Buffer b = this.colors[n];
            if (b.used && index(attached, n) < 0) {
                texture(COLOR_NAMES[n], b.sides[b.side].view, whole(b.format) ? this.nearest : mipmaps.contains(n) ? this.linearMips : this.linear);
            }
        }
        texture("depthtex0", depth, this.nearest);
        texture("depthtex1", this.depth1.view, this.nearest);
        texture("depthtex2", this.depth2.view, this.nearest);
        texture("noisetex", this.noise.view, this.repeat);
        if (this.shadows) {
            for (int n = 0; n < 2; n++) {
                long depthView = this.shadowDepth[this.glassApart ? 1 - n : n == 0 ? 0 : this.shadowSolid].view;
                texture(n == 0 ? "shadowtex0" : "shadowtex1", depthView, this.nearest);
                texture(n == 0 ? "cm_hw_shadowtex0" : "cm_hw_shadowtex1", depthView, this.compare);
                texture(n == 0 ? "shadowcolor0" : "shadowcolor1", this.shadowColor[n] == null ? this.black.view : this.shadowColor[n].view, this.linear);
            }
            texture("shadow", this.shadowDepth[0].view, this.nearest);
            texture("cm_hw_shadow", this.shadowDepth[0].view, this.compare);
            texture("watershadow", this.shadowDepth[0].view, this.nearest);
            texture("cm_hw_watershadow", this.shadowDepth[0].view, this.compare);
        }
        for (Map.Entry<String, Extra> e : this.custom.entrySet()) {
            texture(e.getKey(), e.getValue().texture.view, e.getValue().sampler);
        }
        for (Map.Entry<String, Extra> e : this.customByStage.getOrDefault(stage, Map.of()).entrySet()) {
            texture(e.getKey(), e.getValue().texture.view, e.getValue().sampler);
        }
    }

    private static final String[] COLOR_NAMES = new String[COLORS];

    static {
        for (int n = 0; n < COLORS; n++) {
            COLOR_NAMES[n] = "colortex" + n;
        }
    }

    // ---------------------------------------------------------------- what Minecraft draws

    /** Whether a render pass of Minecraft goes to the pack's buffers. */
    static boolean redirects(GpuTextureView color) {
        return active != null && (phase == Phase.OPAQUE || phase == Phase.HAND || phase == Phase.TRANSLUCENT || phase == Phase.SHADOW_ENTITIES)
            && color.texture() == MinecraftClient.getInstance().getFramebuffer().getColorAttachment();
    }

    /** Minecraft clears the main picture at the start of the world: the pack's buffers are cleared already. */
    static boolean redirects(@Nullable GpuTexture color) {
        return color != null && active != null && phase != Phase.OFF && color == MinecraftClient.getInstance().getFramebuffer().getColorAttachment();
    }

    static void beginPass(@Nullable GpuTextureView depth) {
        ShaderRenderer r = active;
        if (phase == Phase.SHADOW_ENTITIES) {
            r.beginShadow();
            r.bindShadow();
            return;
        }
        int[] set = phase == Phase.TRANSLUCENT ? r.translucentSet : r.opaqueSet;
        op(Recorder.BEGIN_MULTI, set.length, 8 + 8 * set.length);
        l(depth == null ? 0 : ((MetalTextureView) depth).pointer);
        for (int n : set) {
            l(r.colors[n].sides[r.colors[n].side].view);
        }
        // The depth of this pass can't be read while it is drawn to
        r.bind("gbuffers", set, phase == Phase.TRANSLUCENT ? r.depth1.view : r.depth2.view, Set.of());
        texture("normals", r.flatNormal.view, r.nearest);
        texture("specular", r.black.view, r.nearest);
    }

    /** Names packs use for textures Minecraft binds */
    static @Nullable String alias(String name) {
        return switch (name) {
            case "Sampler0" -> "gtexture";
            case "Sampler1" -> "cm_overlay";
            case "Sampler2" -> "lightmap";
            default -> null;
        };
    }

    /** The pack's version of a pipeline; 0: not drawn */
    static long pipeline(RenderPipeline p, MetalDevice device) {
        long[] known = active.pipelines[phase.ordinal()].get(p);
        if (known == null) {
            known = new long[]{active.create(p, device)};
            active.pipelines[phase.ordinal()].put(p, known);
        }
        return known[0];
    }

    private static final Set<String> TERRAIN = Set.of("solid_terrain", "cutout_terrain", "translucent_terrain", "tripwire_terrain", "wireframe");

    private static String program(String p) {
        if (phase == Phase.HAND) {
            return p.equals("glint") ? "gbuffers_armor_glint" : "gbuffers_hand";
        }
        boolean late = phase == Phase.TRANSLUCENT;
        return "gbuffers_" + switch (p) {
            case "solid_terrain", "wireframe" -> "terrain_solid";
            case "cutout_terrain", "tripwire_terrain" -> "terrain_cutout";
            case "translucent_terrain", "translucent_moving_block", "translucent_block" -> "water";
            case "solid_block", "cutout_block", "tripwire_block" -> late ? "block_translucent" : "block";
            case "glint" -> "armor_glint";
            case "eyes", "entity_translucent_emissive" -> "spidereyes";
            case "crumbling" -> "damagedblock";
            case "beacon_beam_opaque", "beacon_beam_translucent" -> "beaconbeam";
            case "lines", "lines_translucent", "lines_translucent_no_depth_write", "lines_depth_bias", "secondary_block_outline" -> "line";
            case "leash", "debug_filled_box", "debug_quads", "debug_points", "debug_triangle_fan", "dragon_rays", "dragon_rays_depth", "water_mask" -> "basic";
            case "lightning" -> "lightning";
            case "sky", "stars", "sunrise_sunset" -> "skybasic";
            case "end_sky", "celestial" -> "skytextured";
            case "clouds", "flat_clouds" -> "clouds";
            case "opaque_particle" -> "particles";
            case "translucent_particle" -> "particles_translucent";
            case "weather", "weather_depth_write", "weather_no_depth_write" -> "weather";
            case "world_border" -> "textured";
            default -> late || p.contains("translucent") || p.contains("shadow") ? "entities_translucent" : "entities";
        };
    }

    //#part create
    private static Transformer.Vertices vertices(VertexFormat f, boolean quads) {
        Set<String> names = new HashSet<>(f.getElementAttributeNames());
        Map<String, Integer> offsets = new HashMap<>();
        List<VertexFormatElement> e = f.getElements();
        for (int n = 0; n < e.size(); n++) {
            offsets.put(f.getElementAttributeNames().get(n), f.getOffset(e.get(n)));
        }
        return new Transformer.Vertices(names, f.getVertexSize(), offsets, quads);
    }

    private long create(RenderPipeline p, MetalDevice device) {
        String location = p.getLocation().getPath().replace("pipeline/", "");
        if (phase == Phase.SHADOW_ENTITIES) {
            if (!p.isWriteDepth() || p.getVertexFormatMode() == VertexFormat.DrawMode.LINES || p.getVertexFormat().getElements().isEmpty()
                || location.contains("text") || location.contains("glint") || location.contains("shadow") || location.contains("portal")) {
                return 0;
            }
            return this.buildShadow(p, this.resolve("shadow_entities"), Transformer.Kind.ENTITY, "a > 0.1");
        }
        if (this.shadows && location.contains("entity_shadow")) {
            return 0; // the round spot under animals: they have real shadows
        }
        int[] set = phase == Phase.TRANSLUCENT ? this.translucentSet : this.opaqueSet;
        int[] formats = Arrays.stream(set).map(n -> this.colors[n].format).toArray();
        BlendFunction blend = p.getBlendFunction().orElse(null);
        String name = program(location);
        Code code = this.resolve(name);
        boolean clouds = location.endsWith("clouds");
        if (clouds && "off".equals(this.pack.properties.get("clouds"))) {
            return 0;
        }
        if (location.equals("sunrise_sunset") && "false".equals(this.pack.properties.get("sky")) || location.equals("water_mask") && code == null) {
            return 0;
        }
        int[] targets = new int[set.length * 6];
        boolean own = clouds || code == null || location.startsWith("end_portal") || location.startsWith("end_gateway") || p.getVertexFormat().getElements().isEmpty();
        if (own) {
            // Minecraft's own shaders, into the picture only
            String[] text = device.sources(p);
            if (text == null || index(set, 0) != 0) {
                return 0;
            }
            System.arraycopy(MetalPipeline.target(p, blend), 0, targets, 0, 6);
            return MetalPipeline.build(p, location + " in " + this.pack.name, text[0], text[1], targets, formats, p.isCull());
        }
        boolean lines = p.getVertexFormatMode() == VertexFormat.DrawMode.LINES;
        Transformer.Kind kind = TERRAIN.contains(location) ? Transformer.Kind.TERRAIN : lines ? Transformer.Kind.LINES : Transformer.Kind.ENTITY;
        String alpha = this.alphaTest(code.name, location);
        Transformer.Result r = this.transformer.transform(code.vertex, code.fragment, kind, vertices(p.getVertexFormat(), p.getVertexFormatMode() == VertexFormat.DrawMode.QUADS),
            false, phase == Phase.HAND, alpha);
        for (int o : r.outputs) {
            int b = o < code.buffers.length ? index(set, code.buffers[o]) : -1;
            if (b >= 0) {
                int[] t = MetalPipeline.target(p, blend);
                if (!this.colors[set[b]].alpha) {
                    t[0] &= 14;
                } else if (t[0] == 14) {
                    t[0] = 15;
                }
                if (whole(formats[b])) {
                    t[1] = 0;
                }
                System.arraycopy(t, 0, targets, b * 6, 6);
            }
        }
        this.blend(code.name, set, targets);
        String[] text = this.transformer.assemble(r, o -> o < code.buffers.length ? index(set, code.buffers[o]) : -1);
        return MetalPipeline.build(p, code.name + " for " + location + " in " + this.pack.name, text[0], text[1], targets, formats, p.isCull());
    }
    //#end part

    private @Nullable String alphaTest(String program, String location) {
        String v = this.pack.properties.get("alphaTest." + program);
        if (v != null) {
            String[] p = v.strip().split("\\s+");
            if (p.length < 2) {
                return null;
            }
            String op = switch (p[0]) {
                case "NEVER" -> null;
                case "LESS" -> "<";
                case "EQUAL" -> "==";
                case "LEQUAL" -> "<=";
                case "GREATER" -> ">";
                case "NOTEQUAL" -> "!=";
                case "GEQUAL" -> ">=";
                default -> null;
            };
            return op == null ? null : "a " + op + " " + Float.parseFloat(p[1]);
        }
        if (location.startsWith("solid") || location.contains("sky") || location.equals("stars") || location.equals("sunrise_sunset") || location.contains("lines")
            || location.equals("leash") || location.equals("lightning") || location.startsWith("translucent_terrain") || location.contains("glint")) {
            return null;
        }
        return "a > 0.1";
    }

    // ---------------------------------------------------------------- shadows

    private void createShadows() {
        this.shadowSize = Math.min(this.number("shadowMapResolution", 1024), 4096);
        Set<Integer> used = new LinkedHashSet<>();
        // Shadow programs may write a color without anybody reading it: that would only cost time
        StringBuilder all = new StringBuilder();
        this.codes.values().forEach(c -> {
            if (c != null) {
                all.append(c.fragment.code());
            }
        });
        this.glassApart = "apart".equals(this.pack.properties.get("crystall.glass")) && this.usesShadow1 && all.indexOf("shadowcolor0") >= 0;
        int small = this.glassApart ? this.shadowSize / 2 : this.shadowSize;
        for (int n = 0; n < 2; n++) {
            int size = n == 0 ? this.shadowSize : small;
            this.shadowDepth[n] = MetalTextureRef.create(252, size, size, 1, "shadowtex" + n);
        }
        for (int n = 0; n < SHADOW_COLORS; n++) {
            if (all.indexOf("shadowcolor" + n) >= 0 || n == 0 && Pattern.compile("\\bshadowcolor\\b").matcher(all).find()) {
                used.add(n);
                this.shadowColor[n] = MetalTextureRef.create(70, small, small, 1, "shadowcolor" + n);
            }
        }
        this.shadowTargets = used.stream().mapToInt(Integer::intValue).toArray();
    }

    //#part shadowPipeline
    private long shadowPipeline(BlockRenderLayer layer) {
        long p = this.shadowPipelines[layer.ordinal()];
        if (p == 0) {
            Code c = this.resolve(switch (layer) {
                case SOLID -> "shadow_solid";
                case TRANSLUCENT -> "shadow_water";
                default -> "shadow_cutout";
            });
            p = this.buildShadow(layer.getPipeline(), c, Transformer.Kind.TERRAIN, layer == BlockRenderLayer.SOLID ? null : "a > 0.1");
            this.shadowPipelines[layer.ordinal()] = p;
        }
        return p;
    }
    //#end part

    /** What is not glass needs no color when the glass has its own map */
    private int[] shadowColors() {
        return this.glassApart && !this.drawsGlass ? new int[0] : this.shadowTargets;
    }

    private void beginShadow() {
        int[] into = this.shadowColors();
        op(Recorder.BEGIN_MULTI, into.length, 8 + 8 * into.length);
        l(this.shadowDepth[this.glassApart && this.drawsGlass ? 1 : 0].view);
        for (int n : into) {
            l(this.shadowColor[n].view);
        }
    }

    //#part buildShadow
    private long buildShadow(RenderPipeline base, Code c, Transformer.Kind kind, @Nullable String alpha) {
            Transformer.Result r = this.transformer.transform(c.vertex, c.fragment, kind, vertices(base.getVertexFormat(), base.getVertexFormatMode() == VertexFormat.DrawMode.QUADS), true, false, alpha);
            int[] buffers = c.buffers;
            int[] into = this.shadowColors();
            int[] targets = new int[into.length * 6];
            for (int o : r.outputs) {
                int at = o < buffers.length ? index(into, buffers[o]) : o < 2 && buffers.length == 1 ? index(into, o) : -1;
                if (at >= 0) {
                    System.arraycopy(new int[]{15, 0, 1, 0, 1, 0}, 0, targets, at * 6, 6);
                }
            }
            String[] text = this.transformer.assemble(r, o -> o < buffers.length ? index(into, buffers[o]) : o < 2 && buffers.length == 1 ? index(into, o) : -1);
            int[] formats = new int[into.length];
            Arrays.fill(formats, 70);
            return MetalPipeline.build(kind == Transformer.Kind.TERRAIN ? net.minecraft.client.gl.RenderPipelines.SOLID_TERRAIN : base,
                c.name + " for " + base.getLocation().getPath() + " in " + this.pack.name, text[0], text[1], targets, formats, false);
    }
    //#end part

    private final List<ChunkBuilder.BuiltChunk> shadowChunks = new ArrayList<>(512);

    //#part drawShadows
    private void drawShadows(ChunkBuilder.BuiltChunk[] chunks, Frame.Input in) {
        int align = MinecraftClient.getInstance() == null ? 256 : Math.max(112, RenderSystem.getDevice().getUniformOffsetAlignment() + 127 & -RenderSystem.getDevice().getUniformOffsetAlignment());
        if (this.sections == null || this.sectionPositions.length != chunks.length) {
            if (this.sections != null) {
                this.sections.close();
            }
            this.sections = new MetalBuffer(GpuBuffer.USAGE_UNIFORM | GpuBuffer.USAGE_MAP_WRITE, (long) align * chunks.length);
            this.sectionPositions = new long[chunks.length];
            Arrays.fill(this.sectionPositions, Long.MIN_VALUE);
        }
        long memory = CM.contents(this.sections.pointer);
        List<ChunkBuilder.BuiltChunk> visible = this.shadowChunks;
        visible.clear();
        boolean water = false;
        int most = 0;
        BlockRenderLayer[] layers = BlockRenderLayer.values();
        for (ChunkBuilder.BuiltChunk c : chunks) {
            var data = c.getCurrentRenderData();
            if (!data.hasData()) {
                continue;
            }
            BlockPos o = c.getOrigin();
            if (!this.frame.inShadow(o.getX() + 8 - in.camera().x, o.getY() + 8 - in.camera().y, o.getZ() + 8 - in.camera().z)) {
                continue;
            }
            long key = o.asLong();
            if (this.sectionPositions[c.index] != key) {
                this.sectionPositions[c.index] = key;
                long at = memory + (long) c.index * align;
                MemoryUtil.memSet(at, 0, align);
                MemoryUtil.memPutFloat(at + 64, 1);
                MemoryUtil.memPutInt(at + 80, o.getX());
                MemoryUtil.memPutInt(at + 84, o.getY());
                MemoryUtil.memPutInt(at + 88, o.getZ());
            }
            visible.add(c);
            for (BlockRenderLayer layer : layers) {
                Buffers b = data.getBuffersForLayer(layer);
                if (b != null) {
                    water |= layer == BlockRenderLayer.TRANSLUCENT;
                    most = Math.max(most, b.getIndexCount());
                }
            }
        }
        RenderSystem.ShapeIndexBuffer shape = RenderSystem.getSequentialBuffer(VertexFormat.DrawMode.QUADS);
        GpuBuffer indices = shape.getIndexBuffer(Math.max(6, most));
        var client = MinecraftClient.getInstance();
        var atlas = client.getTextureManager().getTexture(net.minecraft.client.texture.SpriteAtlasTexture.BLOCK_ATLAS_TEXTURE);
        MetalEncoder encoder = (MetalEncoder) RenderSystem.getDevice().createCommandEncoder();
        op(Recorder.CLEAR, 2, 48);
        l(0);
        l(this.shadowDepth[0].texture);
        i(0);
        i(0);
        Recorder.d(1);
        l(0);
        l(0);
        for (int n : this.shadowTargets) {
            op(Recorder.CLEAR_FLOAT, 0, 24);
            l(this.shadowColor[n].texture);
            for (int k = 0; k < 4; k++) {
                i(Float.floatToRawIntBits(1));
            }
        }
        if (this.glassApart) {
            op(Recorder.CLEAR, 2, 48);
            l(0);
            l(this.shadowDepth[1].texture);
            i(0);
            i(0);
            Recorder.d(1);
            l(0);
            l(0);
        }
        boolean translucent = water && !"false".equals(this.pack.properties.get("shadowTranslucent"));
        this.shadowSolid = translucent && this.usesShadow1 ? 1 : 0;
        int lit = Faces.lit(this.frame.toLight());
        for (int half = 0; half < 2; half++) {
            this.drawsGlass = half == 1;
            if (half == 1) {
                if (!translucent) {
                    break;
                }
                if (this.usesShadow1 && !this.glassApart) {
                    copy(this.shadowDepth[0].texture, this.shadowDepth[1].texture, this.shadowSize, this.shadowSize);
                }
            }
            this.beginShadow();
            MetalPass pass = encoder.shadowPass();
            this.bindShadow();
            RenderSystem.bindDefaultUniforms(pass);
            texture("gtexture", ((MetalTextureView) atlas.getGlTextureView()).pointer, crisp());
            for (BlockRenderLayer layer : layers) {
                if ((layer == BlockRenderLayer.TRANSLUCENT) != (half == 1)) {
                    continue;
                }
                boolean first = true;
                for (ChunkBuilder.BuiltChunk c : visible) {
                    Buffers b = c.getCurrentRenderData().getBuffersForLayer(layer);
                    if (b == null || b.getVertexBuffer().isClosed()) {
                        continue;
                    }
                    if (first) {
                        first = false;
                        op(Recorder.PIPELINE, 0, 8);
                        l(this.shadowPipeline(layer));
                    }
                    pass.setUniform("ChunkSection", new GpuBufferSlice(this.sections, (long) c.index * align, 112));
                    pass.setVertexBuffer(0, b.getVertexBuffer());
                    if (b.getIndexBuffer() == null) {
                        pass.setIndexBuffer(indices, shape.getIndexType());
                    } else {
                        pass.setIndexBuffer(b.getIndexBuffer(), b.getIndexType());
                    }
                    Faces faces = (Object) b instanceof Faces.Holder h && Fast.world() && Fast.faces ? h.crystall$faces() : null;
                    if (faces == null) {
                        pass.drawIndexed(0, 0, b.getIndexCount(), 1);
                    } else {
                        faces.draw(lit, (start, count) -> pass.drawIndexed(0, start * 6, count * 6, 1));
                    }
                }
            }
            pass.close();
            if (half == 0 && !"false".equals(this.pack.properties.get("shadowEntities"))) {
                phase = Phase.SHADOW_ENTITIES;
                ((ShadowEntities) client.worldRenderer).crystall$drawEntities();
                phase = Phase.SHADOW;
            }
        }
    }
    //#end part

    private void bindShadow() {
        op(Recorder.UNIFORM, Recorder.name("CrystallUniforms"), 16);
        l(this.uniforms.pointer);
        l((long) this.uniformAt * this.uniformSlot);
        texture("noisetex", this.noise.view, this.repeat);
        for (Map.Entry<String, Extra> e : this.custom.entrySet()) {
            texture(e.getKey(), e.getValue().texture.view, e.getValue().sampler);
        }
    }
}
