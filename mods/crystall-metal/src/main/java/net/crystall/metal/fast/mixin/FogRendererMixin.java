package net.crystall.metal.fast.mixin;

import java.nio.ByteBuffer;
import net.crystall.metal.fast.FastDraw;
import net.minecraft.client.render.fog.FogRenderer;
import org.joml.Vector4f;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(FogRenderer.class)
abstract class FogRendererMixin {
    @Inject(method = "applyFog(Ljava/nio/ByteBuffer;ILorg/joml/Vector4f;FFFFFF)V", at = @At("HEAD"))
    private void crystall$end(ByteBuffer to, int at, Vector4f color, float start, float end, float flatStart, float flatEnd, float sky, float clouds, CallbackInfo info) {
        FastDraw.fogEnd = color.w() >= 1 ? end : Float.MAX_VALUE;
        FastDraw.fogEndFlat = flatEnd;
    }
}
