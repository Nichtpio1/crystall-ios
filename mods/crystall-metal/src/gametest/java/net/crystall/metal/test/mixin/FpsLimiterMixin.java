package net.crystall.metal.test.mixin;

import net.minecraft.client.option.InactivityFpsLimiter;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

/** Nobody touches the test's window: Minecraft would slow down to 10 frames per second. */
@Mixin(InactivityFpsLimiter.class)
abstract class FpsLimiterMixin {
    @Inject(method = "update", at = @At("HEAD"), cancellable = true)
    private void crystall$noLimit(CallbackInfoReturnable<Integer> info) {
        info.setReturnValue(260);
    }
}
