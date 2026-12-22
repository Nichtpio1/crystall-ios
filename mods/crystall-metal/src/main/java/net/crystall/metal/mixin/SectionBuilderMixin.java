package net.crystall.metal.mixin;

import com.llamalad7.mixinextras.injector.wrapoperation.Operation;
import com.llamalad7.mixinextras.injector.wrapoperation.WrapOperation;
import com.llamalad7.mixinextras.sugar.Local;
import java.util.List;
import java.util.Map;
import net.crystall.metal.ShaderRenderer;
import net.minecraft.block.BlockRenderType;
import net.minecraft.block.BlockState;
import net.minecraft.client.render.BlockRenderLayer;
import net.minecraft.client.render.BufferBuilder;
import net.minecraft.client.render.VertexConsumer;
import net.minecraft.client.render.block.BlockRenderManager;
import net.minecraft.client.render.chunk.SectionBuilder;
import net.minecraft.client.util.math.MatrixStack;
import net.minecraft.fluid.FluidState;
import net.minecraft.util.math.BlockPos;
import net.minecraft.world.BlockRenderView;
import org.lwjgl.system.MemoryUtil;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.Unique;
import org.spongepowered.asm.mixin.injection.At;

/** Light needs one byte per value but gets two. The free ones carry the pack's number of the block. */
@Mixin(SectionBuilder.class)
abstract class SectionBuilderMixin {
    @Unique
    private static final int VERTEX = 32, LIGHT = 24;

    @Unique
    private static void crystall$mark(VertexConsumer vertices, int before, BlockState state) {
        ShaderRenderer r = ShaderRenderer.current();
        if (r == null || before < 0) {
            return;
        }
        BufferBuilderAccessor b = (BufferBuilderAccessor) vertices;
        int count = b.crystall$count() - before;
        int id = r.blocks.get(state) + 1;
        int light = state.getLuminance();
        if (count <= 0) {
            return;
        }
        long p = b.crystall$last() + LIGHT;
        for (int i = 0; i < count; i++, p -= VERTEX) {
            MemoryUtil.memPutByte(p + 1, (byte) id);
            MemoryUtil.memPutByte(p + 3, (byte) (id >> 8));
            // The unused byte after the normal
            MemoryUtil.memPutByte(p + 7, (byte) light);
        }
    }

    @Unique
    private static int crystall$count(VertexConsumer vertices) {
        return ShaderRenderer.isActive() && vertices instanceof BufferBuilderAccessor b ? b.crystall$count() : -1;
    }

    @WrapOperation(method = "build", at = @At(value = "INVOKE", target = "Lnet/minecraft/client/render/block/BlockRenderManager;renderFluid(Lnet/minecraft/util/math/BlockPos;Lnet/minecraft/world/BlockRenderView;Lnet/minecraft/client/render/VertexConsumer;Lnet/minecraft/block/BlockState;Lnet/minecraft/fluid/FluidState;)V"))
    private void crystall$fluid(BlockRenderManager m, BlockPos pos, BlockRenderView world, VertexConsumer vertices, BlockState state, FluidState fluid, Operation<Void> original) {
        int before = crystall$count(vertices);
        original.call(m, pos, world, vertices, state, fluid);
        crystall$mark(vertices, before, fluid.getBlockState());
    }

    @WrapOperation(method = "build", at = @At(value = "INVOKE", target = "Lnet/minecraft/client/render/block/BlockRenderManager;renderBlock(Lnet/minecraft/block/BlockState;Lnet/minecraft/util/math/BlockPos;Lnet/minecraft/world/BlockRenderView;Lnet/minecraft/client/util/math/MatrixStack;Lnet/minecraft/client/render/VertexConsumer;ZLjava/util/List;)V"))
    private void crystall$block(BlockRenderManager m, BlockState state, BlockPos pos, BlockRenderView world, MatrixStack matrices, VertexConsumer vertices, boolean cull, List<?> parts, Operation<Void> original) {
        int before = crystall$count(vertices);
        original.call(m, state, pos, world, matrices, vertices, cull, parts);
        crystall$mark(vertices, before, state);
    }

    /**
     * Fabric API draws the blocks itself: it does so while Minecraft asks how a block is drawn, and then answers "not at
     * all". The method above is never called then, so what it has added to the layers is marked here.
     */
    @WrapOperation(method = "build", at = @At(value = "INVOKE", target = "Lnet/minecraft/block/BlockState;getRenderType()Lnet/minecraft/block/BlockRenderType;"))
    private BlockRenderType crystall$fabric(BlockState state, Operation<BlockRenderType> original, @Local(ordinal = 0) Map<BlockRenderLayer, BufferBuilder> layers) {
        if (!ShaderRenderer.isActive()) {
            return original.call(state);
        }
        int[] before = new int[BlockRenderLayer.values().length];
        layers.forEach((layer, b) -> before[layer.ordinal()] = crystall$count(b));
        BlockRenderType type = original.call(state);
        layers.forEach((layer, b) -> crystall$mark(b, before[layer.ordinal()], state));
        return type;
    }
}
