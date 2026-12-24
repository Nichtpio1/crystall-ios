package net.crystall.bench.mixin;

import net.crystall.bench.Bench;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.gui.hud.InGameHud;
import net.minecraft.client.render.RenderTickCounter;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(InGameHud.class)
abstract class InGameHudMixin {
    // Only the benchmark's own line: no crosshair, no hotbar, no chat
    @Inject(method = "render", at = @At("HEAD"), cancellable = true)
    private void crystall$overlay(DrawContext context, RenderTickCounter counter, CallbackInfo info) {
        if (Bench.overlay(context)) {
            info.cancel();
        }
    }
}
