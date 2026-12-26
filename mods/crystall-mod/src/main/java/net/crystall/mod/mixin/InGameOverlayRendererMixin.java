package net.crystall.mod.mixin;

import net.crystall.mod.Config;
import net.minecraft.client.gui.hud.InGameOverlayRenderer;
import net.minecraft.client.render.VertexConsumerProvider;
import net.minecraft.client.texture.Sprite;
import net.minecraft.client.util.math.MatrixStack;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(InGameOverlayRenderer.class)
abstract class InGameOverlayRendererMixin {
    @Inject(method = "renderFireOverlay", at = @At("HEAD"))
    private static void crystall$lower(MatrixStack matrices, VertexConsumerProvider vertices, Sprite sprite, CallbackInfo ci) {
        matrices.push();
        matrices.translate(0, Config.FIRE.on() ? -0.28F : 0, 0);
    }

    @Inject(method = "renderFireOverlay", at = @At("RETURN"))
    private static void crystall$back(MatrixStack matrices, VertexConsumerProvider vertices, Sprite sprite, CallbackInfo ci) {
        matrices.pop();
    }
}
