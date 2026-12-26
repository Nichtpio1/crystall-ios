package net.crystall.mod.mixin;

import net.crystall.mod.Config;
import net.crystall.mod.Look;
import net.minecraft.client.font.TextRenderer;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.toast.RecipeToast;
import net.minecraft.client.toast.TutorialToast;
import net.minecraft.util.Identifier;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin({RecipeToast.class, TutorialToast.class})
abstract class ToastMixin {
    @Inject(method = "draw", at = @At("HEAD"))
    private void crystall$begin(DrawContext context, TextRenderer font, long time, CallbackInfo ci) {
        Look.toast = Config.WIDGETS.on() && Look.original(Identifier.ofVanilla("textures/gui/sprites/toast/recipe.png"));
    }

    @Inject(method = "draw", at = @At("RETURN"))
    private void crystall$end(DrawContext context, TextRenderer font, long time, CallbackInfo ci) {
        Look.toast = false;
    }
}
