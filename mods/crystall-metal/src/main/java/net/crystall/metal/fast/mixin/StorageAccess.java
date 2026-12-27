package net.crystall.metal.fast.mixin;

import net.minecraft.client.render.BuiltChunkStorage;
import net.minecraft.client.render.chunk.ChunkBuilder;
import org.jspecify.annotations.Nullable;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.gen.Invoker;

@Mixin(BuiltChunkStorage.class)
interface StorageAccess {
    @Invoker("getRenderedChunk")
    ChunkBuilder.@Nullable BuiltChunk crystall$chunk(long section);
}
