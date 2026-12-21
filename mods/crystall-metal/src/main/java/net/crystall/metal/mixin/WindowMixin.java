package net.crystall.metal.mixin;

import net.crystall.metal.CM;
import net.crystall.metal.MetalDevice;
import net.minecraft.client.util.Window;
import org.lwjgl.glfw.GLFW;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.Redirect;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(Window.class)
abstract class WindowMixin {
    /** Metal draws on the window itself, it must not get an OpenGL context. */
    @Redirect(method = "<init>", at = @At(value = "INVOKE", target = "Lorg/lwjgl/glfw/GLFW;glfwWindowHint(II)V", remap = false))
    private void crystall$noOpenGL(int hint, int value) {
        GLFW.glfwWindowHint(hint, hint == GLFW.GLFW_CLIENT_API && CM.usable() ? GLFW.GLFW_NO_API : value);
    }

    @Redirect(method = "setVsync", at = @At(value = "INVOKE", target = "Lorg/lwjgl/glfw/GLFW;glfwSwapInterval(I)V", remap = false))
    private void crystall$vsync(int interval) {
        if (CM.usable()) {
            MetalDevice.setVsync(interval != 0);
        } else {
            GLFW.glfwSwapInterval(interval);
        }
    }

    @Inject(method = "close", at = @At("HEAD"))
    private void crystall$finish(CallbackInfo ci) {
        if (CM.usable()) {
            MetalDevice.finish();
        }
    }
}
