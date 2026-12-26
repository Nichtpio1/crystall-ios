package net.crystall.mod.mixin;

import net.crystall.mod.hud.Hud;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.gui.hud.InGameHud;
import net.minecraft.client.render.RenderTickCounter;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(InGameHud.class)
abstract class InGameHudMixin {
    @Inject(method = "render", at = @At("TAIL"))
    private void crystall$hud(DrawContext context, RenderTickCounter counter, CallbackInfo ci) {
        Hud.draw(context, MinecraftClient.getInstance());
    }

    @Inject(method = "renderStatusEffectOverlay", at = @At("HEAD"), cancellable = true)
    private void crystall$effects(DrawContext context, RenderTickCounter counter, CallbackInfo ci) {
        if (Hud.effects()) {
            ci.cancel();
        }
    }
}
