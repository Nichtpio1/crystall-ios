package net.crystall.metal.mixin;

import net.crystall.metal.CM;
import net.minecraft.client.gl.GpuDeviceInfo;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

@Mixin(GpuDeviceInfo.class)
abstract class GpuDeviceInfoMixin {
    /** New memory for every upload is cheap here (see takeMemory) and keeps the render pass open. */
    @Inject(method = "requiresRecreateOnUploadToBuffer()Z", at = @At("HEAD"), cancellable = true)
    private void crystall$recreate(CallbackInfoReturnable<Boolean> cir) {
        if (CM.usable()) {
            cir.setReturnValue(true);
        }
    }
}
