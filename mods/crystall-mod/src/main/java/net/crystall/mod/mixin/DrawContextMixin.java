package net.crystall.mod.mixin;

import com.mojang.blaze3d.pipeline.RenderPipeline;
import net.crystall.mod.Config;
import net.crystall.mod.Look;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.gui.screen.ingame.HandledScreen;
import net.minecraft.util.Identifier;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

import org.spongepowered.asm.mixin.injection.ModifyVariable;

@Mixin(DrawContext.class)
abstract class DrawContextMixin {
    @Inject(method = "drawGuiTexture(Lcom/mojang/blaze3d/pipeline/RenderPipeline;Lnet/minecraft/util/Identifier;IIIII)V", at = @At("HEAD"), cancellable = true)
    private void crystall$paint(RenderPipeline pipeline, Identifier sprite, int x, int y, int width, int height, int color, CallbackInfo ci) {
        if (Look.paint((DrawContext) (Object) this, sprite, x, y, width, height, color)) {
            ci.cancel();
        }
    }

    /** A part of a picture: the experience bar */
    @Inject(method = "drawGuiTexture(Lcom/mojang/blaze3d/pipeline/RenderPipeline;Lnet/minecraft/util/Identifier;IIIIIIIII)V", at = @At("HEAD"), cancellable = true)
    private void crystall$paintPart(RenderPipeline pipeline, Identifier sprite, int wide, int tall, int u, int v, int x, int y, int width, int height, int color, CallbackInfo ci) {
        if (sprite.getPath().equals("hud/experience_bar_progress") && Look.paint((DrawContext) (Object) this, sprite, x, y, width, height, color)) {
            ci.cancel();
        }
    }

    /** Minecraft writes dark grey on its light inventories */
    @ModifyVariable(method = "drawText(Lnet/minecraft/client/font/TextRenderer;Lnet/minecraft/text/OrderedText;IIIZ)V", at = @At("HEAD"), argsOnly = true, ordinal = 2)
    private int crystall$light(int color) {
        if (Look.toast) {
            return color == 0xFF500050 ? 0xFFB98AE0 : color == 0xFF000000 ? 0xFFF1ECF7 : color;
        }
        return color == 0xFF404040 && Config.CONTAINERS.on() && MinecraftClient.getInstance().currentScreen instanceof HandledScreen ? 0xFFDCD3E6 : color;
    }
}
