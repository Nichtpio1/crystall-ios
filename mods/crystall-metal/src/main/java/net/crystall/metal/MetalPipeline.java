package net.crystall.metal;

import com.mojang.blaze3d.pipeline.BlendFunction;
import com.mojang.blaze3d.pipeline.CompiledRenderPipeline;
import com.mojang.blaze3d.pipeline.RenderPipeline;
import com.mojang.blaze3d.platform.DepthTestFunction;
import com.mojang.blaze3d.platform.DestFactor;
import com.mojang.blaze3d.platform.LogicOp;
import com.mojang.blaze3d.platform.PolygonMode;
import com.mojang.blaze3d.platform.SourceFactor;
import com.mojang.blaze3d.vertex.VertexFormat;
import com.mojang.blaze3d.vertex.VertexFormatElement;
import java.util.List;
import net.minecraft.client.gl.GlImportProcessor;
import net.minecraft.client.gl.ShaderSourceGetter;
import net.minecraft.client.gl.UniformType;
import net.minecraft.client.gl.ShaderLoader;
import com.mojang.blaze3d.shaders.ShaderType;
import org.jspecify.annotations.Nullable;

/** Shaders and drawing state. The native side compiles them on other threads; drawing waits only for what it needs. */
record MetalPipeline(long pointer) implements CompiledRenderPipeline {
    static final MetalPipeline INVALID = new MetalPipeline(0);

    @Override
    public boolean isValid() {
        return this.pointer != 0;
    }

    static MetalPipeline create(RenderPipeline p, ShaderSourceGetter sources) {
        String[] code = sources(p, sources);
        if (code == null) {
            return INVALID;
        }
        return new MetalPipeline(build(p, p.getLocation().toString(), code[0], code[1], target(p, p.getBlendFunction().orElse(null)), new int[0], p.isCull()));
    }

    /** Minecraft's own shaders of a pipeline, or null */
    static String @Nullable [] sources(RenderPipeline p, ShaderSourceGetter sources) {
        String vertex = sources.get(p.getVertexShader(), ShaderType.VERTEX);
        String fragment = sources.get(p.getFragmentShader(), ShaderType.FRAGMENT);
        if (vertex == null || fragment == null) {
            CM.LOGGER.error("Couldn't find the shaders of pipeline {}", p.getLocation());
            return null;
        }
        return new String[]{GlImportProcessor.addDefines(vertex, p.getShaderDefines()), GlImportProcessor.addDefines(fragment, p.getShaderDefines())};
    }

    /** The drawing state of a pipeline of Minecraft with any shaders and color attachments */
    static long build(RenderPipeline p, String label, String vertex, String fragment, int[] targets, int[] formats, boolean cull) {
        boolean test = p.getDepthTestFunction() != DepthTestFunction.NO_DEPTH_TEST;
        VertexFormat format = p.getVertexFormat();
        int[] state = {
            mode(p.getVertexFormatMode()),
            cull ? 1 : 0,
            p.getPolygonMode() == PolygonMode.WIREFRAME ? 1 : 0,
            test ? 1 : 0,
            compare(p.getDepthTestFunction()),
            p.isWriteDepth() ? 1 : 0,
            p.getColorLogic() == LogicOp.OR_REVERSE ? 1 : 0,
            p.wantsDepthTexture() || formats.length > 0 ? 1 : 0,
            format.getVertexSize()
        };
        List<VertexFormatElement> elements = format.getElements();
        int[] attributes = new int[elements.size() * 2];
        for (int i = 0; i < elements.size(); i++) {
            attributes[i * 2] = vertexFormat(elements.get(i));
            attributes[i * 2 + 1] = format.getOffset(elements.get(i));
        }
        List<RenderPipeline.UniformDescription> texel = p.getUniforms().stream().filter(u -> u.type() == UniformType.TEXEL_BUFFER).toList();
        return CM.newPipeline(
            label, vertex, fragment, state, p.getDepthBiasConstant(), p.getDepthBiasScaleFactor(),
            format.getElementAttributeNames().toArray(new String[0]), attributes,
            texel.stream().map(RenderPipeline.UniformDescription::name).toArray(String[]::new),
            texel.stream().mapToInt(u -> MetalTexture.format(u.textureFormat())).toArray(),
            targets, formats
        );
    }

    /** A triangle over the whole picture */
    static long fullscreen(String label, String vertex, String fragment, int[] targets, int[] formats) {
        return CM.newPipeline(
            label, vertex, fragment, new int[]{3, 0, 0, 0, 7, 0, 0, 0, 0}, 0, 0, new String[0], new int[0], new String[0], new int[0], targets, formats
        );
    }

    /** Write mask (red 8, green 4, blue 2, alpha 1) and blending of a color attachment */
    static int[] target(RenderPipeline p, @Nullable BlendFunction blend) {
        return new int[]{
            (p.isWriteColor() ? 14 : 0) | (p.isWriteAlpha() ? 1 : 0),
            blend != null ? 1 : 0,
            blend == null ? 1 : source(blend.sourceColor()),
            blend == null ? 0 : dest(blend.destColor()),
            blend == null ? 1 : source(blend.sourceAlpha()),
            blend == null ? 0 : dest(blend.destAlpha())
        };
    }

    /** MTLPrimitiveType; quads and thick lines arrive as indexed triangles */
    private static int mode(VertexFormat.DrawMode mode) {
        return switch (mode) {
            case POINTS -> 0;
            case DEBUG_LINES -> 1;
            case DEBUG_LINE_STRIP -> 2;
            case TRIANGLES, QUADS, LINES -> 3;
            case TRIANGLE_STRIP -> 4;
            case TRIANGLE_FAN -> 100;
        };
    }

    /** MTLCompareFunction */
    private static int compare(DepthTestFunction f) {
        return switch (f) {
            case NO_DEPTH_TEST -> 7;
            case LESS_DEPTH_TEST -> 1;
            case EQUAL_DEPTH_TEST -> 2;
            case LEQUAL_DEPTH_TEST -> 3;
            case GREATER_DEPTH_TEST -> 4;
        };
    }

    /** MTLBlendFactor */
    private static int source(SourceFactor f) {
        return switch (f) {
            case ZERO -> 0;
            case ONE -> 1;
            case SRC_COLOR -> 2;
            case ONE_MINUS_SRC_COLOR -> 3;
            case SRC_ALPHA -> 4;
            case ONE_MINUS_SRC_ALPHA -> 5;
            case DST_COLOR -> 6;
            case ONE_MINUS_DST_COLOR -> 7;
            case DST_ALPHA -> 8;
            case ONE_MINUS_DST_ALPHA -> 9;
            case SRC_ALPHA_SATURATE -> 10;
            case CONSTANT_COLOR -> 11;
            case ONE_MINUS_CONSTANT_COLOR -> 12;
            case CONSTANT_ALPHA -> 13;
            case ONE_MINUS_CONSTANT_ALPHA -> 14;
        };
    }

    private static int dest(DestFactor f) {
        return switch (f) {
            case ZERO -> 0;
            case ONE -> 1;
            case SRC_COLOR -> 2;
            case ONE_MINUS_SRC_COLOR -> 3;
            case SRC_ALPHA -> 4;
            case ONE_MINUS_SRC_ALPHA -> 5;
            case DST_COLOR -> 6;
            case ONE_MINUS_DST_COLOR -> 7;
            case DST_ALPHA -> 8;
            case ONE_MINUS_DST_ALPHA -> 9;
            case CONSTANT_COLOR -> 11;
            case ONE_MINUS_CONSTANT_COLOR -> 12;
            case CONSTANT_ALPHA -> 13;
            case ONE_MINUS_CONSTANT_ALPHA -> 14;
        };
    }

    /** MTLVertexFormat */
    private static int vertexFormat(VertexFormatElement e) {
        int n = e.count();
        boolean normalized = e.usage() == VertexFormatElement.Usage.NORMAL || e.usage() == VertexFormatElement.Usage.COLOR;
        return switch (e.type()) {
            case FLOAT -> 27 + n;
            case INT -> 31 + n;
            case UINT -> 35 + n;
            case UBYTE -> n == 1 ? (normalized ? 47 : 45) : (normalized ? 5 : -1) + n;
            case BYTE -> n == 1 ? (normalized ? 48 : 46) : (normalized ? 8 : 2) + n;
            case USHORT -> n == 1 ? (normalized ? 51 : 49) : (normalized ? 17 : 11) + n;
            case SHORT -> n == 1 ? (normalized ? 52 : 50) : (normalized ? 20 : 14) + n;
        };
    }
}
