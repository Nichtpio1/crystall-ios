package net.crystall.bench.mixin;

import net.crystall.bench.Bench;
import net.minecraft.client.MinecraftClient;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(MinecraftClient.class)
abstract class MinecraftClientMixin {
    @Inject(method = "tick", at = @At("TAIL"))
    private void crystall$tick(CallbackInfo info) {
        Bench.tick();
    }

    @Inject(method = "render(Z)V", at = @At("HEAD"))
    private void crystall$frame(boolean tick, CallbackInfo info) {
        Bench.frame();
    }
}
