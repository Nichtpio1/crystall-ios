package net.crystall.mod.mixin;

import net.crystall.mod.Touch;
import net.minecraft.client.gui.screen.Screen;
import net.minecraft.client.gui.screen.ingame.HandledScreen;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(Screen.class)
abstract class ScreenMixin {
    /** After the menu has put its own things there, whenever it does */
    @Inject(method = {"init(II)V", "clearAndInit"}, at = @At(value = "INVOKE", target = "Lnet/minecraft/client/gui/screen/Screen;init()V", shift = At.Shift.AFTER))
    private void crystall$bar(CallbackInfo ci) {
        if ((Object) this instanceof HandledScreen<?> box) {
            Touch.bar(box);
        }
    }
}
