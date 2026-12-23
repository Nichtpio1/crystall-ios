"""The shader pack code is written for 1.21.11 (yarn names, crystall-metal/src). These tables turn it into code for 26.3 and later."""
import re

IMPORTS = {
    "net.minecraft.block.Block": "net.minecraft.world.level.block.Block",
    "net.minecraft.block.BlockState": "net.minecraft.world.level.block.state.BlockState",
    "net.minecraft.client.MinecraftClient": "net.minecraft.client.Minecraft",
    "net.minecraft.client.gl.Framebuffer": "com.mojang.blaze3d.pipeline.RenderTarget",
    "net.minecraft.client.gui.screen.Screen": "net.minecraft.client.gui.screens.Screen",
    "net.minecraft.client.gui.screen.option.GameOptionsScreen": "net.minecraft.client.gui.screens.options.OptionsSubScreen",
    "net.minecraft.client.gui.tooltip.Tooltip": "net.minecraft.client.gui.components.Tooltip",
    "net.minecraft.client.gui.widget.ButtonWidget": "net.minecraft.client.gui.components.Button",
    "net.minecraft.client.gui.widget.ClickableWidget": "net.minecraft.client.gui.components.AbstractWidget",
    "net.minecraft.client.gui.widget.CyclingButtonWidget": "net.minecraft.client.gui.components.CycleButton",
    "net.minecraft.client.gui.widget.DirectionalLayoutWidget": "net.minecraft.client.gui.layouts.LinearLayout",
    "net.minecraft.client.network.ClientPlayerEntity": "net.minecraft.client.player.LocalPlayer",
    "net.minecraft.client.render.BlockRenderLayer": "net.minecraft.client.renderer.chunk.ChunkSectionLayer",
    "net.minecraft.client.render.Camera": "net.minecraft.client.Camera",
    "net.minecraft.client.render.GameRenderer": "net.minecraft.client.renderer.GameRenderer",
    "net.minecraft.client.render.chunk.Buffers": "",
    "net.minecraft.client.render.chunk.ChunkBuilder": "net.minecraft.client.renderer.chunk.SectionRenderDispatcher",
    "net.minecraft.client.render.state.SkyRenderState": "net.minecraft.client.renderer.state.level.SkyRenderState",
    "net.minecraft.client.texture.NativeImage": "com.mojang.blaze3d.platform.NativeImage",
    "net.minecraft.entity.effect.StatusEffects": "net.minecraft.world.effect.MobEffects",
    "net.minecraft.item.BlockItem": "net.minecraft.world.item.BlockItem",
    "net.minecraft.item.ItemStack": "net.minecraft.world.item.ItemStack",
    "net.minecraft.registry.Registries": "net.minecraft.core.registries.BuiltInRegistries",
    "net.minecraft.registry.RegistryKeys": "net.minecraft.core.registries.Registries",
    "net.minecraft.screen.ScreenTexts": "net.minecraft.network.chat.CommonComponents",
    "net.minecraft.state.property.Property": "net.minecraft.world.level.block.state.properties.Property",
    "net.minecraft.text.Text": "net.minecraft.network.chat.Component",
    "net.minecraft.util.Formatting": "net.minecraft.ChatFormatting",
    "net.minecraft.util.Hand": "net.minecraft.world.InteractionHand",
    "net.minecraft.util.Identifier": "net.minecraft.resources.Identifier",
    "net.minecraft.util.Util": "net.minecraft.util.Util",
    "net.minecraft.util.math.BlockPos": "net.minecraft.core.BlockPos",
    "net.minecraft.util.math.Vec3d": "net.minecraft.world.phys.Vec3",
    "net.minecraft.world.LightType": "net.minecraft.world.level.LightLayer",
    "net.fabricmc.loader.api.FabricLoader": "",
}

# Whole expressions first, single names after them
TEXT = [
    ("FabricLoader.getInstance().getGameDir()", "MinecraftClient.getInstance().gameDirectory.toPath()"),
    ("FabricLoader.getInstance().getConfigDir()", 'MinecraftClient.getInstance().gameDirectory.toPath().resolve("config")'),
    ("getRegistryKey().getValue()", "dimension().identifier()"),
    ("k.getValue().getPath()", "k.identifier().getPath()"),
    ('mc.player.sendMessage(Text.literal("Shader pack " + selected + " does not work: " + e.getMessage()), false)',
     'mc.player.sendSystemMessage(Text.literal("Shader pack " + selected + " does not work: " + e.getMessage()))'),
    ("mc.worldRenderer.reload()", "mc.levelExtractor.allChanged()"),
    ("getRegistryManager().getOrThrow(", "registryAccess().lookupOrThrow("),
    ("biomes.get(", "biomes.getValue("),
    ("biomes.getRawId(", "biomes.getId("),
    ("Identifier.ofVanilla(", "Identifier.withDefaultNamespace("),
    ("Identifier.tryParse(space, name)", 'Identifier.tryParse(space + ":" + name)'),
    ("BLOCK.containsId(", "BLOCK.containsKey("),
    ("BLOCK.get(", "BLOCK.getValue("),
    ("getStateManager().getStates()", "getStateDefinition().getPossibleStates()"),
    ("getStateManager().getProperty(", "getStateDefinition().getProperty("),
    ("p.name(s.get(p))", "p.getName(s.getValue(p))"),
    ("getFramebuffer()", "gameRenderer.mainRenderTarget()"),
    ("getGamma().getValue()", "gamma().get()"),
    ("mc.options.hudHidden", "mc.gui.hud.isHidden()"),
    ("BlockPos.ofFloored(", "BlockPos.containing("),
    ("net.minecraft.client.texture.SpriteAtlasTexture.BLOCK_ATLAS_TEXTURE", "net.minecraft.client.renderer.texture.TextureAtlas.LOCATION_BLOCKS"),
    ("getGlTexture()", "getTexture()"),
    ("this.client.setScreen(", "this.minecraft.gui.setScreen("),
    ("this.body.addAll(", "this.list.addSmall("),
    ("this.body.addWidgetEntry(w, null)", "this.list.addBig(w)"),
    ("this.layout.addFooter(", "this.layout.addToFooter("),
    ("CyclingButtonWidget.<String>builder(v ->", "CyclingButtonWidget.<String>builder((String v) ->"),
    ("row.add(", "row.addChild("),
    ("ScreenTexts.ON", "ScreenTexts.OPTION_ON"),
    ("ScreenTexts.OFF", "ScreenTexts.OPTION_OFF"),
    ("ScreenTexts.DONE", "ScreenTexts.GUI_DONE"),
    ("Tooltip.of(", "Tooltip.create("),
    ("Util.getOperatingSystem().open(", "com.mojang.blaze3d.Blaze3D.openPath("),
    ("ChunkBuilder.BuiltChunk @Nullable [] chunks", "net.minecraft.client.renderer.@Nullable ViewArea chunks"),
]

WORDS = {
    "BlockRenderLayer": "ChunkSectionLayer", "BuiltChunk": "RenderSection", "ButtonWidget": "Button", "ChunkBuilder": "SectionRenderDispatcher",
    "ClickableWidget": "AbstractWidget", "ClientPlayerEntity": "LocalPlayer", "CyclingButtonWidget": "CycleButton", "DirectionalLayoutWidget": "LinearLayout",
    "Formatting": "ChatFormatting", "Framebuffer": "RenderTarget", "GameOptionsScreen": "OptionsSubScreen", "Hand": "InteractionHand", "LightType": "LightLayer",
    "MinecraftClient": "Minecraft", "Registries": "BuiltInRegistries", "RegistryKeys": "Registries", "ScreenTexts": "CommonComponents", "StatusEffects": "MobEffects",
    "Text": "Component", "Vec3d": "Vec3",
    "getAir": "getAirSupply", "getBottomY": "getMinY", "getCameraPosVec": "getEyePosition", "getClampedViewDistance": "getEffectiveRenderDistance",
    "getColorAttachment": "getColorTexture", "getColorAttachmentView": "getColorTextureView", "getDefaultState": "defaultBlockState",
    "getDepthAttachment": "getDepthTexture", "getDepthAttachmentView": "getDepthTextureView", "getDimension": "dimensionType", "getEffectFadeFactor": "getEffectBlendFactor",
    "getHungerManager": "getFoodData", "getKey": "unwrapKey", "getLightLevel": "getBrightness", "getLuminance": "getLightEmission", "getMaxAir": "getMaxAirSupply",
    "getNightVisionStrength": "nightVisionScale", "getPerspective": "getCameraType", "getRainGradient": "getRainLevel", "getRotationVec": "getViewVector",
    "getStackInHand": "getItemInHand", "getSubmersionType": "getFluidInCamera", "getTemperature": "getBaseTemperature", "getThunderGradient": "getThunderLevel",
    "getTimeOfDay": "getDefaultClockTime", "hasStatusEffect": "hasEffect", "imageId": "getPointer", "initFooter": "addFooter", "isInSneakingPose": "isCrouching",
    "isOnGround": "onGround", "squaredDistanceTo": "distanceToSqr", "textureHeight": "height", "textureWidth": "width",
}

# Names that mean something else in some files
ONLY = {
    "getKey": ("Frame",), "Text": ("PackScreen", "ShadersScreen", "Shaders"), "Hand": ("Frame",), "Registries": ("BlockIds",), "RegistryKeys": ("Values",),
}


def replace_parts(text, parts):
    """//#part x ... //#end part in the shared file, //#part x ... //#end part in the file with the other versions"""
    pattern = re.compile(r"^[ \t]*//#part (\w+)\n(.*?)^[ \t]*//#end part\n", re.S | re.M)
    new = dict(pattern.findall(parts))
    used = set()

    def one(m):
        used.add(m.group(1))
        return new.get(m.group(1), m.group(2))
    text = pattern.sub(one, text)
    if set(new) - used:
        raise SystemExit("No such part in the shared code: %s" % (set(new) - used))
    return text


def translate(name, text, parts, classes):
    text = replace_parts(text.replace("\r\n", "\n"), parts.replace("\r\n", "\n"))

    def imports(m):
        full = m.group(1)
        if full in IMPORTS:
            return "import %s;" % IMPORTS[full] if IMPORTS[full] else ""
        if full.startswith("com.mojang."):
            simple = full.rsplit(".", 1)[1]
            return "import %s;" % classes[simple] if simple in classes else m.group(0) if ".logging." in full else ""
        if full.startswith("net.minecraft."):
            raise SystemExit("%s: no name for %s" % (name, full))
        return m.group(0)
    head = re.compile(r"^import ([\w.]+);$", re.M)
    lines = head.sub(imports, text)
    cut = max((m.end() for m in re.finditer(r"^import .*;$", lines, re.M)), default=0)
    top, body = lines[:cut], lines[cut:]
    # What a part brings is written with the new names: keep it out of the translation
    kept = []

    def keep(m):
        kept.append(m.group(1))
        return "\0%d\0" % (len(kept) - 1)
    body = re.sub(r"//#as is\n(.*?)//#end as is\n", keep, body, flags=re.S)
    for a, b in TEXT:
        body = body.replace(a, b)
    body = re.sub(r"(?<!minecraft)\.world\b", ".level", body)
    if name == "ShaderRenderer":
        body = re.sub(r"\bRenderPipeline\b", "MetalPipeline", body)
    for a, b in WORDS.items():
        if a not in ONLY or name in ONLY[a]:
            body = re.sub(r"\b%s\b" % a, b, body)
    if name in ("PackScreen", "ShadersScreen"):
        body = body.replace(".formatted(", ".withStyle(")
        body = re.sub(r"\bclose\(\)", "onClose()", body)
        body = re.sub(r"\.parent\b", ".lastScreen", body)
        body = body.replace(".values(names)", ".withValues(names)").replace(".values(values)", ".withValues(values)").replace(".build(0, 0, 150, 20,", ".create(0, 0, 150, 20,")
    body = re.sub("\0(\\d+)\0", lambda m: kept[int(m.group(1))], body)
    return top + body
