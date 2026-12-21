package net.crystall.metal.mixin;

import net.minecraft.client.render.BufferBuilder;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.gen.Accessor;

@Mixin(BufferBuilder.class)
interface BufferBuilderAccessor {
    @Accessor("vertexPointer")
    long crystall$last();

    @Accessor("vertexCount")
    int crystall$count();
}
