package net.crystall.metal.mixin;

import com.mojang.blaze3d.systems.GpuDevice;
import com.mojang.blaze3d.systems.RenderSystem;
import net.crystall.metal.CM;
import net.crystall.metal.MetalDevice;
import net.minecraft.client.gl.DynamicUniforms;
import net.minecraft.client.gl.SamplerCache;
import net.minecraft.client.gl.ShaderSourceGetter;
import org.lwjgl.glfw.GLFW;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.Shadow;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.Redirect;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(value = RenderSystem.class, remap = false)
abstract class RenderSystemMixin {
    @Shadow
    private static GpuDevice DEVICE;
    @Shadow
    private static String apiDescription;
    @Shadow
    private static DynamicUniforms dynamicUniforms;
    @Shadow
    private static SamplerCache samplerCache;

    @Inject(method = "initRenderer", at = @At("HEAD"), cancellable = true)
    private static void crystall$metal(long window, int debug, boolean sync, ShaderSourceGetter sources, boolean labels, CallbackInfo ci) {
        if (!CM.usable()) {
            return;
        }
        MetalDevice device = MetalDevice.create(window, sources);
        if (device == null) {
            throw new IllegalStateException(CM.API + " could not be started");
        }
        DEVICE = device;
        apiDescription = device.getImplementationInformation();
        dynamicUniforms = new DynamicUniforms();
        samplerCache.init();
        ci.cancel();
    }

    @Redirect(method = "flipFrame", at = @At(value = "INVOKE", target = "Lorg/lwjgl/glfw/GLFW;glfwSwapBuffers(J)V"))
    private static void crystall$endFrame(long window) {
        if (CM.usable()) {
            MetalDevice.endFrame();
        } else {
            GLFW.glfwSwapBuffers(window);
        }
    }
}
