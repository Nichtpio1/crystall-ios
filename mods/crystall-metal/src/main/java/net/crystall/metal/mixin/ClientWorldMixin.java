package net.crystall.metal.mixin;

import net.crystall.metal.ShaderRenderer;
import net.minecraft.client.world.ClientWorld;
import net.minecraft.util.math.Direction;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

/** Packs shade the sides of blocks by where the sun is. */
@Mixin(ClientWorld.class)
abstract class ClientWorldMixin {
    @Inject(method = "getBrightness", at = @At("HEAD"), cancellable = true)
    private void crystall$even(Direction side, boolean shaded, CallbackInfoReturnable<Float> info) {
        ShaderRenderer r = ShaderRenderer.current();
        if (r != null && !r.oldLighting) {
            info.setReturnValue(1F);
        }
    }
}
