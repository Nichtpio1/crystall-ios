package net.crystall.metal.mixin;

import com.mojang.blaze3d.buffers.GpuBuffer;
import com.mojang.blaze3d.buffers.GpuBufferSlice;
import com.mojang.blaze3d.systems.RenderPass;
import com.mojang.blaze3d.systems.RenderSystem;
import com.mojang.blaze3d.vertex.VertexFormat;
import java.util.OptionalDouble;
import java.util.OptionalInt;
import net.crystall.metal.ShaderRenderer;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gl.Framebuffer;
import net.minecraft.client.gl.RenderPipelines;
import net.minecraft.client.render.BufferBuilder;
import net.minecraft.client.render.BuiltBuffer;
import net.minecraft.client.render.SkyRendering;
import net.minecraft.client.render.VertexFormats;
import net.minecraft.client.util.BufferAllocator;
import net.minecraft.util.math.MathHelper;
import org.joml.Matrix4f;
import org.joml.Vector3f;
import org.joml.Vector4f;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.Unique;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

/**
 * Minecraft's sky is a disc that ends a little above the horizon; below it is only the color the picture was cleared to.
 * Packs paint their sky where the sky is drawn, so they get the rest too, as with OptiFine and Iris.
 */
@Mixin(SkyRendering.class)
abstract class SkyRenderingMixin {
    @Unique
    private static final int CRYSTALL_VERTICES = 10;
    @Unique
    private GpuBuffer crystall$lowerSky;

    @Inject(method = "renderTopSky", at = @At("HEAD"))
    private void crystall$lowerSky(int color, CallbackInfo info) {
        if (!ShaderRenderer.isActive()) {
            return;
        }
        if (this.crystall$lowerSky == null) {
            this.crystall$lowerSky = crystall$build();
        }
        // Without a sky of its own a pack gets Minecraft's, where everything this far away has the color of the fog
        GpuBufferSlice transforms = RenderSystem.getDynamicUniforms().write(
            RenderSystem.getModelViewMatrix(), ShaderRenderer.fogColor(new Vector4f()), new Vector3f(), new Matrix4f()
        );
        Framebuffer target = MinecraftClient.getInstance().getFramebuffer();
        try (RenderPass pass = RenderSystem.getDevice().createCommandEncoder().createRenderPass(
            () -> "Lower sky", target.getColorAttachmentView(), OptionalInt.empty(), target.getDepthAttachmentView(), OptionalDouble.empty()
        )) {
            pass.setPipeline(RenderPipelines.POSITION_SKY);
            RenderSystem.bindDefaultUniforms(pass);
            pass.setUniform("DynamicTransforms", transforms);
            pass.setVertexBuffer(0, this.crystall$lowerSky);
            pass.draw(0, CRYSTALL_VERTICES);
        }
    }

    /** A cone from the rim of Minecraft's disc down to a point far below, seen from inside. */
    @Unique
    private static GpuBuffer crystall$build() {
        try (BufferAllocator memory = new BufferAllocator(CRYSTALL_VERTICES * VertexFormats.POSITION.getVertexSize())) {
            BufferBuilder builder = new BufferBuilder(memory, VertexFormat.DrawMode.TRIANGLE_FAN, VertexFormats.POSITION);
            builder.vertex(0, -512, 0);
            for (int a = -180; a <= 180; a += 45) {
                float r = a * (float) (Math.PI / 180);
                builder.vertex(-512 * MathHelper.cos(r), 16, 512 * MathHelper.sin(r));
            }
            try (BuiltBuffer built = builder.end()) {
                return RenderSystem.getDevice().createBuffer(() -> "Lower sky", GpuBuffer.USAGE_VERTEX, built.getBuffer());
            }
        }
    }

    @Inject(method = "close", at = @At("TAIL"))
    private void crystall$close(CallbackInfo info) {
        if (this.crystall$lowerSky != null) {
            this.crystall$lowerSky.close();
            this.crystall$lowerSky = null;
        }
    }
}
