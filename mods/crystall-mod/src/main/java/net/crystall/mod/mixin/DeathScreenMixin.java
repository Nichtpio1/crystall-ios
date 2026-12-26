package net.crystall.mod.mixin;

import net.crystall.mod.Config;
import net.crystall.mod.Paint;
import net.crystall.mod.Words;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.gui.screen.DeathScreen;
import net.minecraft.client.gui.screen.Screen;
import net.minecraft.text.Text;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(DeathScreen.class)
abstract class DeathScreenMixin extends Screen {
    DeathScreenMixin(Text title) {
        super(title);
    }

    @Inject(method = "render", at = @At("TAIL"))
    private void crystall$place(DrawContext context, int mouseX, int mouseY, float delta, CallbackInfo ci) {
        if (Config.DEATH.on() && client.player != null) {
            var at = client.player.getBlockPos();
            context.drawCenteredTextWithShadow(textRenderer, Words.text("died", at.getX() + ", " + at.getY() + ", " + at.getZ()), width / 2, 115, Paint.TEXT);
        }
    }
}
