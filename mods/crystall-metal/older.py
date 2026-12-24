#!/usr/bin/env python3
"""Makes the sources for Minecraft 1.21.9 and 1.21.10 out of those for 1.21.11: older.py <new folder>
Every change below must fit exactly as often as it says, so that a change in src/ is noticed here."""
import os, re, shutil, sys

out = sys.argv[1]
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
print("sources for 1.21.10 in", out)
