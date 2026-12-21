package net.crystall.metal.mixin;

import com.mojang.blaze3d.systems.ProjectionType;
import com.mojang.blaze3d.systems.RenderSystem;
import net.crystall.metal.HandDrawer;
import net.crystall.metal.ShaderRenderer;
import net.crystall.metal.Shaders;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.render.BufferBuilderStorage;
import net.minecraft.client.render.Camera;
import net.minecraft.client.render.GameRenderer;
import net.minecraft.client.render.ProjectionMatrix3;
import net.minecraft.client.render.RenderTickCounter;
import net.minecraft.client.render.command.RenderDispatcher;
import net.minecraft.entity.LivingEntity;
import org.joml.Matrix4f;
import org.joml.Quaternionf;
import org.spongepowered.asm.mixin.Final;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.Shadow;
import org.spongepowered.asm.mixin.Unique;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(GameRenderer.class)
abstract class GameRendererMixin implements HandDrawer {
    @Shadow
    @Final
    private MinecraftClient client;
    @Shadow
    @Final
    private Camera camera;
    @Shadow
    @Final
    private BufferBuilderStorage buffers;
    @Shadow
    @Final
    private RenderDispatcher entityRenderDispatcher;
    @Shadow
    @Final
    private ProjectionMatrix3 hudProjectionMatrix;
    @Unique
    private boolean crystall$handDone, crystall$drawingHand;
    @Unique
    private float crystall$tick;

    @Shadow
    private float getFov(Camera camera, float tick, boolean changing) {
        throw new AssertionError();
    }

    @Shadow
    private void renderHand(float tick, boolean sleeping, Matrix4f view) {
        throw new AssertionError();
    }

    @Inject(method = "renderWorld", at = @At("HEAD"))
    private void crystall$prepare(RenderTickCounter counter, CallbackInfo info) {
        this.crystall$handDone = false;
        this.crystall$tick = counter.getTickProgress(true);
        Shaders.beforeWorld();
    }

    @Override
    public void crystall$drawHand() {
        if (this.crystall$handDone) {
            return;
        }
        this.crystall$handDone = true;
        this.crystall$drawingHand = true;
        // What waits to be drawn still belongs to the world
        this.entityRenderDispatcher.render();
        this.buffers.getEntityVertexConsumers().draw();
        ShaderRenderer.hand(true);
        RenderSystem.backupProjectionMatrix();
        RenderSystem.setProjectionMatrix(
            this.hudProjectionMatrix.set(this.client.getWindow().getFramebufferWidth(), this.client.getWindow().getFramebufferHeight(),
                this.getFov(this.camera, this.crystall$tick, false)),
            ProjectionType.PERSPECTIVE
        );
        RenderSystem.getModelViewStack().pushMatrix().identity();
        boolean sleeping = this.client.getCameraEntity() instanceof LivingEntity e && e.isSleeping();
        this.renderHand(this.crystall$tick, sleeping, new Matrix4f().rotation(this.camera.getRotation().conjugate(new Quaternionf())));
        this.entityRenderDispatcher.render();
        this.buffers.getEntityVertexConsumers().draw();
        RenderSystem.getModelViewStack().popMatrix();
        RenderSystem.restoreProjectionMatrix();
        ShaderRenderer.hand(false);
        this.crystall$drawingHand = false;
    }

    @Inject(method = "renderHand", at = @At("HEAD"), cancellable = true)
    private void crystall$once(float tick, boolean sleeping, Matrix4f view, CallbackInfo info) {
        if (this.crystall$handDone && !this.crystall$drawingHand) {
            info.cancel();
        }
    }

    @Inject(
        method = "renderWorld",
        at = @At(
            value = "INVOKE",
            target = "Lnet/minecraft/client/render/WorldRenderer;render(Lnet/minecraft/client/util/ObjectAllocator;Lnet/minecraft/client/render/RenderTickCounter;ZLnet/minecraft/client/render/Camera;Lorg/joml/Matrix4f;Lorg/joml/Matrix4f;Lorg/joml/Matrix4f;Lcom/mojang/blaze3d/buffers/GpuBufferSlice;Lorg/joml/Vector4f;Z)V",
            shift = At.Shift.AFTER
        )
    )
    private void crystall$end(RenderTickCounter counter, CallbackInfo info) {
        ShaderRenderer.end();
    }
}
