package net.crystall.mod.mixin;

import net.crystall.mod.Config;
import net.crystall.mod.Crystall;
import net.crystall.mod.Touch;
import net.crystall.mod.gui.PauseScreen;
import net.crystall.mod.gui.StartScreen;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gui.screen.GameMenuScreen;
import net.minecraft.client.gui.screen.Screen;
import net.minecraft.client.world.ClientWorld;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

import org.spongepowered.asm.mixin.Shadow;
import org.spongepowered.asm.mixin.Unique;
import org.spongepowered.asm.mixin.injection.ModifyArg;
import org.spongepowered.asm.mixin.injection.ModifyVariable;

@Mixin(MinecraftClient.class)
abstract class MinecraftClientMixin {
    @Shadow
    public ClientWorld world;
    @Shadow
    private boolean disconnecting;
    @Unique
    private boolean crystall$seen;

    @Inject(method = "tick", at = @At("TAIL"))
    private void crystall$tick(CallbackInfo ci) {
        Crystall.tick((MinecraftClient) (Object) this);
    }

    @Inject(method = "setScreen", at = @At(value = "INVOKE", target = "Lnet/minecraft/client/gui/screen/Screen;onDisplayed()V"))
    private void crystall$larger(Screen screen, CallbackInfo ci) {
        Touch.fit((MinecraftClient) (Object) this, ((MinecraftClient) (Object) this).currentScreen);
    }

    @Inject(method = "setScreen", at = @At(value = "INVOKE", target = "Lnet/minecraft/client/Mouse;lockCursor()V"))
    private void crystall$usual(Screen screen, CallbackInfo ci) {
        Touch.fit((MinecraftClient) (Object) this, null);
    }

    @ModifyArg(method = "onResolutionChanged", at = @At(value = "INVOKE", target = "Lnet/minecraft/client/util/Window;setScaleFactor(I)V"))
    private int crystall$scale(int usual) {
        return Touch.scale(((MinecraftClient) (Object) this).currentScreen, usual);
    }

    @ModifyVariable(method = "setScreen", at = @At("HEAD"), argsOnly = true)
    private Screen crystall$screen(Screen screen) {
        if (!Config.MENUS.on()) {
            return screen;
        }
        if (StartScreen.replaces(screen) || screen == null && world == null && !disconnecting) {
            boolean first = !crystall$seen;
            crystall$seen = true;
            return new StartScreen(first);
        }
        if (screen != null && screen.getClass() == GameMenuScreen.class && ((GameMenuScreen) screen).shouldShowMenu()) {
            return new PauseScreen();
        }
        return screen;
    }
}
