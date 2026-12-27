package net.crystall.metal.fast.mixin;

import com.llamalad7.mixinextras.injector.ModifyExpressionValue;
import com.llamalad7.mixinextras.sugar.Local;
import it.unimi.dsi.fastutil.objects.ObjectArrayList;
import net.crystall.metal.fast.Fast;
import net.crystall.metal.fast.FastDraw;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.render.BuiltChunkStorage;
import net.minecraft.client.render.Camera;
import net.minecraft.client.render.Frustum;
import net.minecraft.client.render.RenderTickCounter;
import net.minecraft.client.render.SectionRenderState;
import net.minecraft.client.render.WorldRenderer;
import net.minecraft.client.render.chunk.ChunkBuilder;
import net.minecraft.client.render.state.WorldRenderState;
import net.minecraft.entity.Entity;
import net.minecraft.entity.Leashable;
import net.minecraft.util.math.Box;
import net.minecraft.util.math.ChunkSectionPos;
import net.minecraft.util.math.MathHelper;
import org.joml.Matrix4fc;
import org.spongepowered.asm.mixin.Final;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.Shadow;
import org.spongepowered.asm.mixin.Unique;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

@Mixin(WorldRenderer.class)
abstract class WorldRendererMixin {
    @Shadow
    @Final
    private MinecraftClient client;
    @Shadow
    @Final
    private ObjectArrayList<ChunkBuilder.BuiltChunk> builtChunks;
    @Shadow
    private BuiltChunkStorage chunks;

    @Inject(method = "renderBlockLayers", at = @At("HEAD"), cancellable = true)
    private void crystall$lists(Matrix4fc view, double x, double y, double z, CallbackInfoReturnable<SectionRenderState> info) {
        if (Fast.world() && Fast.lists) {
            info.setReturnValue(FastDraw.prepare(this.builtChunks, view, x, y, z));
        }
    }

    // ---- the picture with the shine around things, which almost never has anything in it

    @Unique
    private boolean crystall$outlined;

    @ModifyExpressionValue(method = "render", at = @At(value = "FIELD", target = "Lnet/minecraft/client/render/state/WorldRenderState;hasOutline:Z"))
    private boolean crystall$outlined(boolean has) {
        return this.crystall$outlined = has;
    }

    /** Laying an empty picture over the finished one costs as much as a full one. Nobody looks at it, so it is not even wiped */
    @Inject(method = "drawEntityOutlinesFramebuffer", at = @At("HEAD"), cancellable = true)
    private void crystall$nothingShines(CallbackInfo info) {
        if (Fast.world() && Fast.outline && !this.crystall$outlined) {
            info.cancel();
        }
    }

    // ---- things in pieces of the world that are hidden behind others

    @Inject(method = "fillEntityRenderStates", at = @At("HEAD"))
    private void crystall$pieces(Camera camera, Frustum frustum, RenderTickCounter counter, WorldRenderState state, CallbackInfo info) {
        if (Fast.world() && Fast.entities && this.chunks != null) {
            FastDraw.seen(this.builtChunks);
        } else {
            FastDraw.unknown();
        }
    }

    @ModifyExpressionValue(method = "fillEntityRenderStates", at = @At(value = "INVOKE", target = "Lnet/minecraft/client/render/entity/EntityRenderManager;shouldRender(Lnet/minecraft/entity/Entity;Lnet/minecraft/client/render/Frustum;DDD)Z"))
    private boolean crystall$hidden(boolean drawn, @Local Entity entity) {
        return drawn && this.crystall$seen(entity);
    }

    @Unique
    private boolean crystall$seen(Entity entity) {
        // Names and outlines show through walls, ropes and beams reach further than their owner
        if (entity.shouldRenderName() || entity instanceof net.minecraft.entity.player.PlayerEntity
            || entity instanceof Leashable l && l.isLeashed() || entity instanceof net.minecraft.entity.mob.GuardianEntity || this.client.hasOutline(entity)) {
            return true;
        }
        Box box = entity.getBoundingBox();
        int x0 = MathHelper.floor(box.minX - 0.5) >> 4, x1 = MathHelper.floor(box.maxX + 0.5) >> 4, y0 = MathHelper.floor(box.minY - 0.5) >> 4;
        int y1 = MathHelper.floor(box.maxY + 0.5) >> 4, z0 = MathHelper.floor(box.minZ - 0.5) >> 4, z1 = MathHelper.floor(box.maxZ + 0.5) >> 4;
        if ((long) (x1 - x0 + 1) * (y1 - y0 + 1) * (z1 - z0 + 1) > 27) {
            return true;
        }
        for (int x = x0; x <= x1; x++) {
            for (int y = y0; y <= y1; y++) {
                for (int z = z0; z <= z1; z++) {
                    ChunkBuilder.BuiltChunk c = ((StorageAccess) this.chunks).crystall$chunk(ChunkSectionPos.asLong(x, y, z));
                    // Outside of the world nothing hides it
                    if (c == null || FastDraw.isSeen(c.index)) {
                        return true;
                    }
                }
            }
        }
        FastDraw.hidden++;
        return false;
    }
}
