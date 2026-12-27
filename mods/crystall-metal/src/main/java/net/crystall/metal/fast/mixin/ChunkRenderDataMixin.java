package net.crystall.metal.fast.mixin;

import net.crystall.metal.fast.Faces;
import net.minecraft.client.render.BlockRenderLayer;
import net.minecraft.client.render.BuiltBuffer;
import net.minecraft.client.render.chunk.Buffers;
import net.minecraft.client.render.chunk.ChunkRenderData;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.Shadow;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(ChunkRenderData.class)
abstract class ChunkRenderDataMixin {
    @Shadow
    public abstract Buffers getBuffersForLayer(BlockRenderLayer layer);

    @Inject(method = "upload", at = @At("RETURN"))
    private void crystall$faces(BlockRenderLayer layer, BuiltBuffer built, long section, CallbackInfo info) {
        Buffers b = this.getBuffersForLayer(layer);
        if (b != null) {
            ((Faces.Holder) (Object) b).crystall$faces(((Faces.Holder) built).crystall$faces());
        }
    }
}
