#!/usr/bin/env python3
"""Only for the test build: the names and types a version of Minecraft offers where the backend touches it (no code).
api.py <client.jar> <java home>"""
import os, re, subprocess, sys, zipfile

jar, java = sys.argv[1:3]
WANTED = """RenderPipelines ViewArea GameRenderer LevelRenderer SkyRenderer SectionCompiler RenderSectionRegion ProjectionMatrixBuffer Projection
FeatureRenderDispatcher FeatureRenderDispatcher$PreparedFrame VideoSettingsScreen OptionsSubScreen Camera TextureManager TextureHandle RenderPassLayout Subpass
RenderSystem CommandEncoder RenderPass RenderPassDescriptor ChunkSectionLayer SectionRenderDispatcher SectionRenderDispatcher$RenderSection FluidRenderer
BufferBuilder VertexFormat RenderPipeline CameraRenderState LevelRenderState SkyRenderState GameRenderState RenderBuffers DynamicGpuData FrontendCommandEncoder
FrontendRenderPass FogData AbstractTexture TextureAtlas RenderTarget CompiledRenderPipeline FrameGraphBuilder SectionMesh CompiledSectionMesh ClientLevel LevelExtractor
RotatingSectionStorage FirstPersonHandsAndItemsRenderer ItemInHandRenderer GuiRenderer OptionsList GpuBackend GpuDevice GpuDeviceBackend CommandEncoderBackend RenderPassBackend GlBackend GlDevice GpuBuffer GpuTexture GpuTextureView GpuSampler
CompiledRenderPipeline RenderPipelines DynamicUniforms PreferredGraphicsApi Window Minecraft GpuSurfaceBackend GpuSurface GpuFence ShaderSource""".split()
CALLS = ("LevelRenderer", "GameRenderer", "SkyRenderer", "SectionCompiler")
with zipfile.ZipFile(jar) as z:
    names = [n[:-6] for n in z.namelist() if n.endswith(".class")]
for w in WANTED:
    for n in names:
        if n.rsplit("/", 1)[-1] == w:
            t = subprocess.run([os.path.join(java, "bin", "javap"), "-p"] + (["-c"] if w in CALLS else []) + ["-cp", jar, n.replace("/", ".")], capture_output=True, text=True).stdout
            print("==", n)
            for line in t.split("\n"):
                m = re.search(r"// (?:Interface)?Method (\S+)", line)
                if m:
                    print("      ->", m.group(1))
                elif line.startswith("  ") and line.rstrip().endswith(";") and not re.match(r"\s+\d+:", line) or line.startswith("public") or "class " in line[:40]:
                    print(line)
    if not any(n.rsplit("/", 1)[-1] == w for n in names):
        print("== no", w, [n for n in names if w.lower()[:14] in n.lower()][:6])
