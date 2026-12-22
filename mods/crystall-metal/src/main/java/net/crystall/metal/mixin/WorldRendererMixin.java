package net.crystall.metal.mixin;

import com.mojang.blaze3d.buffers.GpuBufferSlice;
import net.crystall.metal.ShaderRenderer;
import net.crystall.metal.shaders.Frame;
import net.minecraft.client.gl.PostEffectProcessor;
import net.minecraft.client.render.BuiltChunkStorage;
import net.minecraft.client.render.Camera;
import net.minecraft.client.render.RenderTickCounter;
import net.minecraft.client.render.WorldRenderer;
import net.minecraft.client.render.state.WorldRenderState;
import net.minecraft.client.util.ObjectAllocator;
import org.joml.Matrix4f;
import org.joml.Vector4f;
import org.spongepowered.asm.mixin.Final;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.Shadow;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

@Mixin(WorldRenderer.class)
abstract class WorldRendererMixin implements net.crystall.metal.ShadowEntities {
    @Shadow
    @Final
    private WorldRenderState worldRenderState;
    @Shadow
    private BuiltChunkStorage chunks;

    @Inject(method = "render", at = @At(value = "INVOKE", target = "Lnet/minecraft/client/render/FrameGraphBuilder;run(Lnet/minecraft/client/util/ObjectAllocator;Lnet/minecraft/client/render/FrameGraphBuilder$Profiler;)V"))
    private void crystall$begin(
        ObjectAllocator allocator, RenderTickCounter counter, boolean outline, Camera camera, Matrix4f view, Matrix4f projection, Matrix4f culling,
        GpuBufferSlice fog, Vector4f fogColor, boolean sky, CallbackInfo info
    ) {
        if (ShaderRenderer.isActive()) {
            ShaderRenderer.begin(
                new Frame.Input(camera, camera.getCameraPos(), view, projection, fogColor, this.worldRenderState.skyRenderState, counter.getTickProgress(false)),
                this.chunks == null ? null : this.chunks.chunks
            );
        }
    }

    /** Fabulous graphics draw into pictures of their own; packs sort translucent things themselves. */
    @Inject(method = "getTransparencyPostEffectProcessor", at = @At("HEAD"), cancellable = true)
    private void crystall$noExtraPictures(CallbackInfoReturnable<PostEffectProcessor> info) {
        if (ShaderRenderer.isActive()) {
            info.setReturnValue(null);
        }
    }

    @Shadow
    @Final
    private net.minecraft.client.render.command.OrderedRenderCommandQueueImpl entityRenderCommandQueue;
    @Shadow
    @Final
    private net.minecraft.client.render.command.RenderDispatcher entityRenderDispatcher;
    @Shadow
    @Final
    private net.minecraft.client.render.BufferBuilderStorage bufferBuilders;

    @Shadow
    private void pushEntityRenders(net.minecraft.client.util.math.MatrixStack matrices, net.minecraft.client.render.state.WorldRenderState state, net.minecraft.client.render.command.OrderedRenderCommandQueue queue) {
    }

    @Shadow
    private void renderBlockEntities(net.minecraft.client.util.math.MatrixStack matrices, net.minecraft.client.render.state.WorldRenderState state, net.minecraft.client.render.command.OrderedRenderCommandQueueImpl queue) {
    }

    @Override
    public void crystall$drawEntities() {
        var matrices = new net.minecraft.client.util.math.MatrixStack();
        this.pushEntityRenders(matrices, this.worldRenderState, this.entityRenderCommandQueue);
        this.renderBlockEntities(matrices, this.worldRenderState, this.entityRenderCommandQueue);
        this.entityRenderDispatcher.render();
        this.entityRenderDispatcher.endLayeredCustoms();
        this.bufferBuilders.getEntityVertexConsumers().draw();
        this.bufferBuilders.getOutlineVertexConsumers().draw();
    }
}
