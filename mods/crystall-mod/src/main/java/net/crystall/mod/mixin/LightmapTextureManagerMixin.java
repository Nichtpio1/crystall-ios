package net.crystall.mod.mixin;

import com.llamalad7.mixinextras.injector.ModifyExpressionValue;
import net.crystall.mod.Config;
import net.minecraft.client.render.LightmapTextureManager;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;

@Mixin(LightmapTextureManager.class)
abstract class LightmapTextureManagerMixin {
    /** The second one is the brightness of the options, the first the strength of the darkness effect */
    @ModifyExpressionValue(method = "update", at = @At(value = "INVOKE", target = "Ljava/lang/Double;floatValue()F", ordinal = 1))
    private float crystall$bright(float gamma) {
        return Config.BRIGHT.on() ? 15 : gamma;
    }
}
