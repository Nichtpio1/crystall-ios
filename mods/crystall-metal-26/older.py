"""Minecraft 26.1 draws like 1.21.11, only with Mojang's names, and its backends look like those of 26.2. So its backend is
made from the one of crystall-metal. Every change must fit exactly as often as it says, so that a change there is noticed here."""
import re

FILES = ["MetalBuffer", "MetalDevice", "MetalEncoder", "MetalPass", "MetalPipeline", "MetalSampler", "MetalTexture", "MetalTextureView"]

# Classes with another name here; the others keep theirs
NAMES = {"GlImportProcessor": "GlslPreprocessor", "ShaderSourceGetter": "ShaderSource"}

BACKEND = """package net.crystall.metal;

import com.mojang.blaze3d.GLFWErrorCapture;
import com.mojang.blaze3d.shaders.GpuDebugOptions;
import com.mojang.blaze3d.shaders.ShaderSource;
import com.mojang.blaze3d.systems.BackendCreationException;
import com.mojang.blaze3d.systems.GpuBackend;
import com.mojang.blaze3d.systems.GpuDevice;
import org.lwjgl.glfw.GLFW;

/** Takes the place of OpenGL in Minecraft's list of graphics backends (see MetalAgent). */
public final class MetalBackend implements GpuBackend {
    @Override
    public String getName() {
        return "Metal";
    }

    @Override
    public void setWindowHints() {
        GLFW.glfwWindowHint(GLFW.GLFW_CLIENT_API, GLFW.GLFW_NO_API);
    }

    @Override
    public void handleWindowCreationErrors(GLFWErrorCapture.Error error) throws BackendCreationException {
        throw new BackendCreationException(error == null ? "The window could not be created" : error.toString());
    }

    @Override
    public GpuDevice createDevice(long window, ShaderSource shaders, GpuDebugOptions debug) {
        MetalDevice device = CM.usable() ? MetalDevice.create(window, shaders) : null;
        if (device == null) {
            throw new IllegalStateException("Metal could not be started");
        }
        return new GpuDevice(device);
    }
}
"""

# file: (old, new, how often)
CHANGES = {
    "MetalDevice": [
        ("implements GpuDevice {", "implements GpuDeviceBackend {", 1),
        ("public CommandEncoder createCommandEncoder", "public CommandEncoderBackend createCommandEncoder", 1),
        ("    /** Minecraft swaps the window's buffers here. */\n    public static void endFrame()", "    @Override\n    public void presentFrame()", 1),
        ("    public static void setVsync(", "    @Override\n    public boolean isZZeroToOne() {\n        return false;\n    }\n\n    @Override\n    public void setVsync(", 1),
    ],
    "MetalEncoder": [
        ("implements CommandEncoder {", "implements CommandEncoderBackend {", 1),
        ("public RenderPass createRenderPass", "public RenderPassBackend createRenderPass", 2),
        ("    void passClosed() {", "    @Override\n    public boolean isInRenderPass() {\n        return this.passOpen;\n    }\n\n    void passClosed() {", 1),
        ("    @Override\n    public GpuBuffer.MappedView mapBuffer(GpuBuffer buffer", "    public GpuBuffer.MappedView mapBuffer(GpuBuffer buffer", 1),
        ("    @Override\n    public void writeToTexture(GpuTexture target, NativeImage source) {", "    public void writeToTexture(GpuTexture target, NativeImage source) {", 1),
        ("source.getFormat().getChannelCount()", "source.format().components()", 1),
        ("format.getChannelCount()", "format.components()", 1),
        ("source.imageId()", "source.getPointer()", 1),
    ],
    "MetalPass": [
        ("implements RenderPass {", "implements RenderPassBackend {", 1),
        ("RenderObject<T>", "RenderPass.Draw<T>", 2),
        ("UniformUploader", "RenderPass.UniformUploader", 2),
        ("this.drawIndexed(0, o.", "this.drawIndexed(o.baseVertex(), o.", 1),
        ("getMagFilterMode", "getMagFilter", 1),
        ("ShaderRenderer.pipeline(pipeline, this.device)", "ShaderRenderer.pipeline(this.device.pipeline(pipeline), this.device)", 1),
        ("    private void open() {", "    @Override\n    public boolean isClosed() {\n        return this.closed;\n    }\n\n    private void open() {", 1),
    ],
    "MetalPipeline": [
        ("GlslPreprocessor.addDefines(", "GlslPreprocessor.injectDefines(", 2),
        ("p.getBlendFunction().orElse(null)", "p.getColorTargetState().blendFunction().orElse(null)", 1),
        ("        boolean test = p.getDepthTestFunction() != DepthTestFunction.NO_DEPTH_TEST;\n", "        DepthStencilState depth = p.getDepthStencilState();\n", 1),
        ("            test ? 1 : 0,\n            compare(p.getDepthTestFunction()),\n            p.isWriteDepth() ? 1 : 0,\n            p.getColorLogic() == LogicOp.OR_REVERSE ? 1 : 0,\n",
         "            depth != null ? 1 : 0,\n            depth == null ? 7 : compare(depth.depthTest()),\n            depth != null && depth.writeDepth() ? 1 : 0,\n            0,\n", 1),
        ("p.getDepthBiasConstant(), p.getDepthBiasScaleFactor()", "depth == null ? 0 : depth.depthBiasConstant(), depth == null ? 0 : depth.depthBiasScaleFactor()", 1),
        ("(p.isWriteColor() ? 14 : 0) | (p.isWriteAlpha() ? 1 : 0)", "mask(p.getColorTargetState())", 1),
        ("    /** MTLPrimitiveType;", "    private static int mask(ColorTargetState t) {\n        return (t.writeRed() ? 8 : 0) | (t.writeGreen() ? 4 : 0) | (t.writeBlue() ? 2 : 0) | (t.writeAlpha() ? 1 : 0);\n    }\n\n    /** MTLPrimitiveType;", 1),
        ("VertexFormat.DrawMode", "VertexFormat.Mode", 1),
        ("compare(DepthTestFunction f)", "compare(CompareOp f)", 1),
        ("            case NO_DEPTH_TEST -> 7;\n            case LESS_DEPTH_TEST -> 1;\n            case EQUAL_DEPTH_TEST -> 2;\n            case LEQUAL_DEPTH_TEST -> 3;\n            case GREATER_DEPTH_TEST -> 4;\n",
         "            case NEVER_PASS -> 0;\n            case LESS_THAN -> 1;\n            case EQUAL -> 2;\n            case LESS_THAN_OR_EQUAL -> 3;\n            case GREATER_THAN -> 4;\n            case NOT_EQUAL -> 5;\n            case GREATER_THAN_OR_EQUAL -> 6;\n            case ALWAYS_PASS -> 7;\n", 1),
        ("e.usage() == VertexFormatElement.Usage.NORMAL || e.usage() == VertexFormatElement.Usage.COLOR", "e.normalized()", 1),
    ],
    "MetalSampler": [("getMinFilterMode", "getMinFilter", 1), ("getMagFilterMode", "getMagFilter", 1), ("getMaxLevelOfDetail", "getMaxLod", 1)],
    "MetalTexture": [("new TextureAllocationException(", "new IllegalStateException(", 1)],
}
MORE = ["GpuDeviceBackend", "CommandEncoderBackend", "RenderPassBackend", "DepthStencilState", "ColorTargetState", "CompareOp", "RenderPass"]


def make(read, classes):
    """The sources for 26.1: {file: text}. read(name) gives one of crystall-metal, classes the full name of a class here."""
    out = {"MetalBackend.java": BACKEND}
    for name in FILES:
        text = read(name).replace("\r\n", "\n")
        for a, b in NAMES.items():
            text = re.sub(r"\b%s\b" % a, b, text)
        for old, new, times in CHANGES.get(name, []):
            if text.count(old) != times:
                raise SystemExit("26.1, %s: %d times instead of %d: %s" % (name, text.count(old), times, old))
            text = text.replace(old, new)
        head, body = text.split("\n\n", 1)
        kept = [l for l in body.split("\n") if not re.match(r"import (com\.mojang|net\.minecraft)\.", l)]
        body = "\n".join(kept)
        used = {m for l in text.split("\n") for m in re.findall(r"^import (?:com\.mojang|net\.minecraft)\.[\w.]*?(\w+);$", l)} | set(MORE)
        lines = ["import %s;" % classes[n] for n in sorted(used) if n in classes and re.search(r"\b%s\b" % n, body)]
        out[name + ".java"] = head + "\n\n" + "\n".join(lines) + "\n" + body
    return out
