package net.crystall.metal.mixin;

import com.mojang.blaze3d.vertex.VertexFormat;
import com.mojang.blaze3d.vertex.VertexFormatElement;
import net.crystall.metal.CM;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.Shadow;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

/** The vertices of lines are 23 bytes long. Vulkan wants numbers to start at multiples of their size: a byte is left free. */
@Mixin(value = VertexFormat.Builder.class, remap = false)
abstract class VertexFormatMixin {
    @Shadow
    private int offset;

    @Shadow
    public abstract VertexFormat.Builder padding(int bytes);

    @Inject(method = "add", at = @At("HEAD"))
    private void crystall$align(String name, VertexFormatElement element, CallbackInfoReturnable<VertexFormat.Builder> cir) {
        if (CM.VULKAN && element.type() == VertexFormatElement.Type.FLOAT && this.offset % 4 != 0) {
            this.padding(4 - this.offset % 4);
        }
    }

    @Inject(method = "build", at = @At("HEAD"))
    private void crystall$alignEnd(CallbackInfoReturnable<VertexFormat> cir) {
        if (CM.VULKAN && this.offset % 4 != 0) {
            this.padding(4 - this.offset % 4);
        }
    }
}
