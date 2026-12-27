package net.crystall.metal.fast.mixin;

import net.crystall.metal.fast.FastDraw;
import net.minecraft.client.gl.GpuSampler;
import net.minecraft.client.render.BlockRenderLayerGroup;
import net.minecraft.client.render.SectionRenderState;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(SectionRenderState.class)
abstract class SectionRenderStateMixin {
    // Not at the very start: what others do before a layer (a shader pack before the water) comes first
    @Inject(method = "renderSection", at = @At(value = "INVOKE", target = "Lcom/mojang/blaze3d/systems/RenderSystem;getSequentialBuffer(Lcom/mojang/blaze3d/vertex/VertexFormat$DrawMode;)Lcom/mojang/blaze3d/systems/RenderSystem$ShapeIndexBuffer;"), cancellable = true)
    private void crystall$draw(BlockRenderLayerGroup group, GpuSampler sampler, CallbackInfo info) {
        if (FastDraw.mine((SectionRenderState) (Object) this)) {
            FastDraw.render(group, sampler);
            info.cancel();
        }
    }
}
