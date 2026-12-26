package net.crystall.mod.mixin;

import net.crystall.mod.Touch;
import net.crystall.mod.Zoom;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.Mouse;
import net.minecraft.client.input.MouseInput;
import org.spongepowered.asm.mixin.Final;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.Shadow;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

import org.spongepowered.asm.mixin.injection.ModifyArg;

@Mixin(Mouse.class)
abstract class MouseMixin {
    @Shadow
    @Final
    private MinecraftClient client;

    @Inject(method = "onMouseButton", at = @At("HEAD"), cancellable = true)
    private void crystall$finger(long window, MouseInput input, int action, CallbackInfo ci) {
        if (Touch.button(client, (Mouse) (Object) this, window, input, action)) {
            ci.cancel();
        }
    }

    @Inject(method = "onCursorPos", at = @At("TAIL"))
    private void crystall$moved(long window, double x, double y, CallbackInfo ci) {
        Touch.moved(client, (Mouse) (Object) this, window);
    }

    @Inject(method = "tick", at = @At("TAIL"))
    private void crystall$frame(CallbackInfo ci) {
        Touch.frame(client, (Mouse) (Object) this);
    }

    @Inject(method = "onMouseScroll", at = @At("HEAD"), cancellable = true)
    private void crystall$zoom(long window, double sideways, double up, CallbackInfo ci) {
        if (Zoom.scroll(up)) {
            ci.cancel();
        }
    }

    @ModifyArg(method = "updateMouse", at = @At(value = "INVOKE", target = "Lnet/minecraft/client/network/ClientPlayerEntity;changeLookDirection(DD)V"), index = 0)
    private double crystall$slowerX(double by) {
        return Zoom.slower(by);
    }

    @ModifyArg(method = "updateMouse", at = @At(value = "INVOKE", target = "Lnet/minecraft/client/network/ClientPlayerEntity;changeLookDirection(DD)V"), index = 1)
    private double crystall$slowerY(double by) {
        return Zoom.slower(by);
    }
}
