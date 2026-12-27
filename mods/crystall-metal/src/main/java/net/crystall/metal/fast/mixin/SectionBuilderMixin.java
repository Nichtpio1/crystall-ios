package net.crystall.metal.fast.mixin;

import com.mojang.blaze3d.systems.VertexSorter;
import net.crystall.metal.fast.Faces;
import net.minecraft.client.render.BlockRenderLayer;
import net.minecraft.client.render.chunk.BlockBufferAllocatorStorage;
import net.minecraft.client.render.chunk.ChunkRendererRegion;
import net.minecraft.client.render.chunk.SectionBuilder;
import net.minecraft.util.math.ChunkSectionPos;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

@Mixin(SectionBuilder.class)
abstract class SectionBuilderMixin {
    @Inject(method = "build", at = @At("RETURN"))
    private void crystall$sort(ChunkSectionPos pos, ChunkRendererRegion region, VertexSorter sorter, BlockBufferAllocatorStorage buffers, CallbackInfoReturnable<SectionBuilder.RenderData> info) {
        info.getReturnValue().buffers.forEach((layer, built) -> {
            // Water and glass are sorted by distance
            if (layer == BlockRenderLayer.SOLID || layer == BlockRenderLayer.CUTOUT) {
                ((Faces.Holder) built).crystall$faces(Faces.sort(built));
            }
        });
    }
}
