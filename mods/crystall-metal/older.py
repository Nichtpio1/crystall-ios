#!/usr/bin/env python3
"""Makes the sources for an older Minecraft out of those for 1.21.11: older.py <new folder> <version>
1.21.10 also fits 1.21.9, and 1.21.8 also 1.21.6 and 1.21.7.
Every change below must fit exactly as often as it says, so that a change in src/ is noticed here."""
import os, re, shutil, sys

out, version = sys.argv[1:3]
here = os.path.dirname(os.path.abspath(__file__))
shutil.rmtree(out, ignore_errors=True)
shutil.copytree(os.path.join(here, "src"), os.path.join(out, "src"))
MAIN = "src/main/java/net/crystall/metal/"

def change(path, *changes):
    p = os.path.join(out, path)
    s = open(p, encoding="utf-8").read()
    for old, new, *times in changes:
        assert s.count(old) == (times[0] if times else 1), (path, old, s.count(old))
        s = s.replace(old, new)
    open(p, "w", encoding="utf-8", newline="\n").write(s)

def add(path, text):
    open(os.path.join(out, path), "w", encoding="utf-8", newline="\n").write(text)

# The faster world (net.crystall.metal.fast) is only for 1.21.11
WITH_SIDES = """                    Faces faces = (Object) b instanceof Faces.Holder h && Fast.world() && Fast.faces ? h.crystall$faces() : null;
                    if (faces == null) {
                        pass.drawIndexed(0, 0, b.getIndexCount(), 1);
                    } else {
                        faces.draw(lit, (start, count) -> pass.drawIndexed(0, start * 6, count * 6, 1));
                    }
"""
SLOW = [("import net.crystall.metal.fast.Faces;\nimport net.crystall.metal.fast.Fast;\n", ""), ("        int lit = Faces.lit(this.frame.toLight());\n", ""),
    (WITH_SIDES, "                    pass.drawIndexed(0, 0, b.getIndexCount(), 1);\n")]
change(MAIN + "ShaderRenderer.java", *SLOW)
shutil.rmtree(os.path.join(out, MAIN + "fast"))
os.remove(os.path.join(out, "src/main/resources/crystall-fast.mixins.json"))
change("src/main/resources/fabric.mod.json", ('    "crystall-metal.mixins.json",\n    "crystall-fast.mixins.json"\n', '    "crystall-metal.mixins.json"\n'))
os.remove(os.path.join(out, "src/gametest/java/net/crystall/metal/test/BenchTest.java"))
change("src/gametest/resources/fabric.mod.json", ('PictureTest",\n      "net.crystall.metal.test.BenchTest"', 'PictureTest"'))
change("src/gametest/java/net/crystall/metal/test/Picture.java", ("try (var scope = client.worldRenderer.startDrawingGizmos()) {", "{"))

# Samplers are no objects yet: every texture has its own way of being read
add(MAIN + "GpuSampler.java", """package net.crystall.metal;

import com.mojang.blaze3d.textures.AddressMode;
import com.mojang.blaze3d.textures.FilterMode;
import java.util.OptionalDouble;

abstract class GpuSampler implements AutoCloseable {
    public abstract AddressMode getAddressModeU();

    public abstract AddressMode getAddressModeV();

    public abstract FilterMode getMinFilterMode();

    public abstract FilterMode getMagFilterMode();

    public abstract int getMaxAnisotropy();

    public abstract OptionalDouble getMaxLevelOfDetail();

    @Override
    public abstract void close();
}
""")
change(MAIN + "MetalSampler.java", ("import net.minecraft.client.gl.GpuSampler;\n", ""))
change(MAIN + "MetalTexture.java",
    ("import com.mojang.blaze3d.textures.GpuTexture;\n", "import com.mojang.blaze3d.textures.AddressMode;\nimport com.mojang.blaze3d.textures.FilterMode;\nimport com.mojang.blaze3d.textures.GpuTexture;\n"),
    ("    private boolean closed;\n", """    private boolean closed;
    private static final MetalSampler[] SAMPLERS = new MetalSampler[32];

    MetalSampler sampler() {
        int k = this.addressModeU.ordinal() | this.addressModeV.ordinal() << 1 | this.minFilter.ordinal() << 2 | this.magFilter.ordinal() << 3 | (this.useMipmaps ? 16 : 0);
        if (SAMPLERS[k] == null) {
            SAMPLERS[k] = new MetalSampler(this.addressModeU, this.addressModeV, this.minFilter, this.magFilter, 1,
                this.useMipmaps ? java.util.OptionalDouble.empty() : java.util.OptionalDouble.of(0));
        }
        return SAMPLERS[k];
    }
"""))
change(MAIN + "MetalPass.java",
    ("import net.minecraft.client.gl.GpuSampler;\n", ""),
    ("    public void bindTexture(String name, @Nullable GpuTextureView view, @Nullable GpuSampler sampler) {\n",
     "    public void bindSampler(String name, @Nullable GpuTextureView view) {\n        GpuSampler sampler = view == null ? null : ((MetalTexture) view.texture()).sampler();\n"))

# Buffers are at most 2 GB, sizes and offsets are int
change(MAIN + "MetalBuffer.java", ("super(usage, size);", "super(usage, (int) size);"))
change(MAIN + "MetalEncoder.java",
    ("GpuBuffer target, long offset, Runnable", "GpuBuffer target, int offset, Runnable", 2),
    ("import com.mojang.blaze3d.systems.GpuQuery;\n", ""))
p = os.path.join(out, MAIN + "MetalEncoder.java")
s = open(p, encoding="utf-8").read()
s, n = re.subn(r"\n    @Override\n    public GpuQuery timerQueryBegin.*\Z", "}\n", s, flags=re.S)
assert n == 1
open(p, "w", encoding="utf-8", newline="\n").write(s)

SOURCES = ("ShaderSourceGetter", "BiFunction<Identifier, ShaderType, String>")
IMPORTS = "import com.mojang.blaze3d.shaders.ShaderType;\nimport java.util.function.BiFunction;\nimport net.minecraft.util.Identifier;\n"
change(MAIN + "MetalDevice.java",
    ("import net.minecraft.client.gl.GpuSampler;\nimport net.minecraft.client.gl.ShaderSourceGetter;\n", IMPORTS),
    (*SOURCES, 4),
    ("    @Override\n    public GpuSampler createSampler", "    GpuSampler createSampler"),
    ("int usage, long size)", "int usage, int size)"),
    ("    @Override\n    public int getMaxSupportedAnisotropy", "    int getMaxSupportedAnisotropy"))
change(MAIN + "MetalPipeline.java",
    ("import com.mojang.blaze3d.shaders.ShaderType;\n", ""),
    ("import net.minecraft.client.gl.ShaderSourceGetter;\n", IMPORTS),
    (*SOURCES, 2),
    ("sources.get(", "sources.apply(", 2),
    ("            case POINTS -> 0;\n", ""),
    # The fishing line
    ("case TRIANGLE_STRIP -> 4;", "case TRIANGLE_STRIP, LINE_STRIP -> 4;"))
change(MAIN + "mixin/RenderSystemMixin.java",
    ("import net.minecraft.client.gl.SamplerCache;\nimport net.minecraft.client.gl.ShaderSourceGetter;\n", IMPORTS),
    SOURCES,
    ("    @Shadow\n    private static SamplerCache samplerCache;\n", ""),
    ("        samplerCache.init();\n", ""))
change(MAIN + "mixin/SectionRenderStateMixin.java", ("import net.minecraft.client.gl.GpuSampler;\n", ""), ("group, GpuSampler sampler, ", "group, "))
change(MAIN + "mixin/SkyRenderingMixin.java", ("(int color, CallbackInfo", "(float red, float green, float blue, CallbackInfo"), ("new Vector3f(), new Matrix4f()\n", "new Vector3f(), new Matrix4f(), 1\n"))

# Screens
change(MAIN + "gui/PackScreen.java", ("v, v)), now).values(names)", "v, v))).values(names).initially(now)"), ("+ suffix), now).values(values)", "+ suffix)).values(values).initially(now)"))

# The sky's state
change(MAIN + "shaders/Frame.java", ("in.sky.sunAngle", "in.sky.solarAngle"), ("in.sky.moonPhase == null ? 0 : in.sky.moonPhase.ordinal()", "in.sky.moonPhase"))

# Pieces of the world are drawn like everything else: their place is in DynamicTransforms, relative to the camera.
# The pack's shadows bring their own places, relative to the world, as with 1.21.11
change(MAIN + "shaders/Transformer.java",
    ("            if (terrain) {\n                s.append(\"\"\"\n                    layout(std140) uniform ChunkSection", "            if (terrain && shadow) {\n                s.append(\"\"\"\n                    layout(std140) uniform ChunkSection"),
    ("                    layout(std140) uniform Globals { ivec3 cm_CameraBlockPos; vec3 cm_CameraOffset; };\n", ""),
    ("(vec3(cm_ChunkPosition - cm_CameraBlockPos) + cm_CameraOffset)", "(vec3(cm_ChunkPosition - cm_u_cameraPositionInt) - cm_u_cameraPositionFract)"))
change(MAIN + "ShaderRenderer.java",
    ("RenderPipelines.SOLID_TERRAIN", "RenderPipelines.SOLID"),
    ("(long) c.index * align, 112)", "c.index * align, 112)"),
    ('Set.of("solid_terrain", "cutout_terrain", "translucent_terrain", "tripwire_terrain", "wireframe")',
     'Set.of("solid", "cutout_mipped", "cutout", "translucent", "tripwire", "translucent_moving_block", "wireframe")'),
    ('case "solid_terrain", "wireframe"', 'case "solid", "wireframe"'),
    ('case "cutout_terrain", "tripwire_terrain"', 'case "cutout_mipped", "cutout", "tripwire"'),
    ('case "translucent_terrain", "translucent_moving_block", "translucent_block"', 'case "translucent", "translucent_moving_block"'),
    ('case "solid_block", "cutout_block", "tripwire_block" -> late ? "block_translucent" : "block";\n', ''),
    ('case "lines", ', 'case "lines", "line_strip", '),
    ("boolean lines = p.getVertexFormatMode() == VertexFormat.DrawMode.LINES;",
     "boolean lines = p.getVertexFormatMode() == VertexFormat.DrawMode.LINES || p.getVertexFormatMode() == VertexFormat.DrawMode.LINE_STRIP;"),
    ('case "weather", ', 'case "weather", "weather_depth", "weather_no_depth", '),
    ('location.startsWith("translucent_terrain")', 'location.equals("translucent")'))
change("src/main/resources/fabric.mod.json", ('"minecraft": "~1.21.11"', '"minecraft": ">=1.21.9 <=1.21.10"'))
change("src/gametest/java/net/crystall/metal/test/PictureTest.java",
    ("gamerule advance_time false", "gamerule doDaylightCycle false"),
    ("gamerule advance_weather false", "gamerule doWeatherCycle false"),
    ("gamerule spawn_mobs false", "gamerule doMobSpawning false"))

if version in ("1.21.6", "1.21.7", "1.21.8"):
    # Not asked for by 1.21.6, but it does no harm there: so one file fits all three
    change(MAIN + "MetalEncoder.java", ("    @Override\n    public void copyToBuffer(", "    public void copyToBuffer("))
    # The world is drawn directly, without collecting what is to be drawn (states and command queues) first
    os.remove(os.path.join(out, MAIN + "mixin/GpuDeviceInfoMixin.java"))
    change("src/main/resources/crystall-metal.mixins.json", ('    "GpuDeviceInfoMixin",\n', ""))
    change("src/main/resources/fabric.mod.json", (">=1.21.9 <=1.21.10", ">=1.21.6 <=1.21.8"))
    # The square that covers the screen is made at the start here, for the effects after the world (blurred menus)
    change(MAIN + "mixin/RenderSystemMixin.java",
        ("    @Shadow\n    private static DynamicUniforms dynamicUniforms;\n", "    @Shadow\n    private static DynamicUniforms dynamicUniforms;\n    @Shadow\n    private static com.mojang.blaze3d.buffers.GpuBuffer QUAD_VERTEX_BUFFER;\n"),
        ("        dynamicUniforms = new DynamicUniforms();\n", """        dynamicUniforms = new DynamicUniforms();
        java.nio.ByteBuffer corners = java.nio.ByteBuffer.allocateDirect(48).order(java.nio.ByteOrder.nativeOrder());
        for (float f : new float[] {0, 0, 0, 1, 0, 0, 1, 1, 0, 0, 1, 0}) {
            corners.putFloat(f);
        }
        QUAD_VERTEX_BUFFER = device.createBuffer(() -> "Quad", com.mojang.blaze3d.buffers.GpuBuffer.USAGE_VERTEX, corners.flip());
"""))
    add(MAIN + "shaders/SkyRenderState.java", """package net.crystall.metal.shaders;

import net.minecraft.client.render.Camera;
import net.minecraft.client.world.ClientWorld;

public final class SkyRenderState {
    final float solarAngle;
    final int moonPhase, skyColor;

    public SkyRenderState(ClientWorld world, Camera camera, float tick) {
        this.solarAngle = world.getSkyAngleRadians(tick);
        this.moonPhase = world.getMoonPhase();
        this.skyColor = world.getSkyColor(camera.getPos(), tick);
    }
}
""")
    change(MAIN + "shaders/Frame.java", ("import net.minecraft.client.render.state.SkyRenderState;\n", ""))
    change(MAIN + "MetalEncoder.java",
        ("GpuTexture target, ByteBuffer source, NativeImage.Format", "GpuTexture target, java.nio.IntBuffer source, NativeImage.Format"),
        ("(long) width * height * channels > source.remaining()", "(long) width * height * channels > source.remaining() * 4L"),
        ('" + source.remaining() + " bytes for', '" + source.remaining() * 4L + " bytes for'))
    change(MAIN + "mixin/GameRendererMixin.java",
        ("import net.minecraft.client.render.command.RenderDispatcher;\n", ""),
        ("    @Shadow\n    @Final\n    private RenderDispatcher entityRenderDispatcher;\n", ""),
        ("        this.entityRenderDispatcher.render();\n", "", 2),
        ("Lorg/joml/Matrix4f;Lorg/joml/Matrix4f;Lorg/joml/Matrix4f;Lcom", "Lorg/joml/Matrix4f;Lorg/joml/Matrix4f;Lcom"))
    path = MAIN + "mixin/WorldRendererMixin.java"
    change(path,
        ("import net.minecraft.client.render.state.WorldRenderState;\n", ""),
        ("    @Shadow\n    @Final\n    private WorldRenderState worldRenderState;\n", "    @Shadow\n    private net.minecraft.client.world.ClientWorld world;\n    @org.spongepowered.asm.mixin.Unique\n    private RenderTickCounter crystall$counter;\n    @org.spongepowered.asm.mixin.Unique\n    private Camera crystall$camera;\n"),
        ("Matrix4f projection, Matrix4f culling,", "Matrix4f projection,"),
        ("        if (ShaderRenderer.isActive()) {\n            ShaderRenderer.begin(", "        this.crystall$counter = counter;\n        this.crystall$camera = camera;\n        if (ShaderRenderer.isActive()) {\n            ShaderRenderer.begin("),
        ("this.worldRenderState.skyRenderState", "new net.crystall.metal.shaders.SkyRenderState(this.world, camera, counter.getTickProgress(false))"))
    p = os.path.join(out, path)
    s = open(p, encoding="utf-8").read()
    start = "    @Shadow\n    @Final\n    private net.minecraft.client.render.command.OrderedRenderCommandQueueImpl"
    assert s.count(start) == 1
    s = s[:s.index(start)] + """    @Shadow
    @Final
    private net.minecraft.client.render.BufferBuilderStorage bufferBuilders;
    @Shadow
    @Final
    private java.util.List<net.minecraft.entity.Entity> renderedEntities;

    @Shadow
    private void renderEntities(net.minecraft.client.util.math.MatrixStack matrices, net.minecraft.client.render.VertexConsumerProvider.Immediate consumers, Camera camera, RenderTickCounter counter, java.util.List<net.minecraft.entity.Entity> entities) {
    }

    @Shadow
    private void renderBlockEntities(net.minecraft.client.util.math.MatrixStack matrices, net.minecraft.client.render.VertexConsumerProvider.Immediate consumers, net.minecraft.client.render.VertexConsumerProvider.Immediate effects, Camera camera, float tick) {
    }

    @Override
    public void crystall$drawEntities() {
        var matrices = new net.minecraft.client.util.math.MatrixStack();
        var consumers = this.bufferBuilders.getEntityVertexConsumers();
        this.renderEntities(matrices, consumers, this.crystall$camera, this.crystall$counter, this.renderedEntities);
        this.renderBlockEntities(matrices, consumers, this.bufferBuilders.getEffectVertexConsumers(), this.crystall$camera, this.crystall$counter.getTickProgress(false));
        consumers.draw();
        this.bufferBuilders.getEffectVertexConsumers().draw();
        this.bufferBuilders.getOutlineVertexConsumers().draw();
    }
}
"""
    open(p, "w", encoding="utf-8", newline="\n").write(s)
print("sources for", version, "in", out)
