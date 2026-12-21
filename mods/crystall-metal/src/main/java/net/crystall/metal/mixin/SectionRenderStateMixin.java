package net.crystall.metal.mixin;

import net.crystall.metal.HandDrawer;
import net.crystall.metal.ShaderRenderer;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gl.GpuSampler;
import net.minecraft.client.render.BlockRenderLayerGroup;
import net.minecraft.client.render.SectionRenderState;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(SectionRenderState.class)
abstract class SectionRenderStateMixin {
    @Inject(method = "renderSection", at = @At("HEAD"))
    private void crystall$beforeTranslucent(BlockRenderLayerGroup group, GpuSampler sampler, CallbackInfo info) {
        if (group == BlockRenderLayerGroup.TRANSLUCENT && ShaderRenderer.drawing()) {
            ((HandDrawer) MinecraftClient.getInstance().gameRenderer).crystall$drawHand();
            ShaderRenderer.beforeTranslucent();
        }
    }
}
