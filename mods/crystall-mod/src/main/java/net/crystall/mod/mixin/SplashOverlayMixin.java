package net.crystall.mod.mixin;

import com.llamalad7.mixinextras.injector.ModifyExpressionValue;
import java.util.Optional;
import java.util.function.Consumer;
import net.crystall.mod.Config;
import net.crystall.mod.Look;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gui.screen.SplashOverlay;
import net.minecraft.resource.ResourceReload;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(SplashOverlay.class)
abstract class SplashOverlayMixin {
    @Inject(method = "<init>", at = @At("RETURN"))
    private void crystall$again(MinecraftClient client, ResourceReload reload, Consumer<Optional<Throwable>> then, boolean fade, CallbackInfo ci) {
        Look.forget();
    }

    @ModifyExpressionValue(method = "render", at = @At(value = "INVOKE", target = "Ljava/util/function/IntSupplier;getAsInt()I"))
    private int crystall$color(int color) {
        return Config.MENUS.on() ? 0xFF17131C : color;
    }
}
