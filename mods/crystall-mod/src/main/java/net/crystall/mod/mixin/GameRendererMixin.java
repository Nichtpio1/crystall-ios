package net.crystall.mod.mixin;

import net.crystall.mod.Zoom;
import net.minecraft.client.render.Camera;
import net.minecraft.client.render.GameRenderer;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

@Mixin(GameRenderer.class)
abstract class GameRendererMixin {
    @Inject(method = "getFov", at = @At("RETURN"), cancellable = true)
    private void crystall$zoom(Camera camera, float tick, boolean changing, CallbackInfoReturnable<Float> info) {
        float factor = changing ? Zoom.factor() : 1;
        if (factor != 1) {
            info.setReturnValue(info.getReturnValueF() / factor);
        }
    }
}
