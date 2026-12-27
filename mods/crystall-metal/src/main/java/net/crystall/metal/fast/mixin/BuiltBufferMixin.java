package net.crystall.metal.fast.mixin;

import net.crystall.metal.fast.Faces;
import net.minecraft.client.render.BuiltBuffer;
import org.jspecify.annotations.Nullable;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.Unique;

@Mixin(BuiltBuffer.class)
abstract class BuiltBufferMixin implements Faces.Holder {
    @Unique
    private @Nullable Faces crystall$faces;

    @Override
    public @Nullable Faces crystall$faces() {
        return this.crystall$faces;
    }

    @Override
    public void crystall$faces(@Nullable Faces faces) {
        this.crystall$faces = faces;
    }
}
