package net.crystall.metal.fast.mixin;

import net.crystall.metal.fast.Upscale;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gl.Framebuffer;
import org.spongepowered.asm.mixin.Final;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.Mutable;
import org.spongepowered.asm.mixin.Shadow;

@Mixin(MinecraftClient.class)
abstract class MinecraftClientMixin implements Upscale.Client {
    @Shadow
    @Final
    @Mutable
    private Framebuffer framebuffer;

    @Override
    public void crystall$framebuffer(Framebuffer f) {
        this.framebuffer = f;
    }
}
