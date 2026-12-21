package net.crystall.metal.mixin;

import net.crystall.metal.CM;
import net.crystall.metal.Shaders;
import net.crystall.metal.gui.ShadersScreen;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gui.screen.Screen;
import net.minecraft.client.gui.screen.option.GameOptionsScreen;
import net.minecraft.client.gui.screen.option.VideoOptionsScreen;
import net.minecraft.client.gui.widget.ButtonWidget;
import net.minecraft.client.option.GameOptions;
import net.minecraft.text.Text;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(VideoOptionsScreen.class)
abstract class VideoOptionsScreenMixin extends GameOptionsScreen {
    private VideoOptionsScreenMixin(Screen parent, GameOptions options, Text title) {
        super(parent, options, title);
    }

    @Inject(method = "addOptions", at = @At("HEAD"))
    private void crystall$shaders(CallbackInfo info) {
        if (CM.usable() && Shaders.READY) {
            this.body.addWidgetEntry(
                ButtonWidget.builder(Text.literal("Shader Packs..."), b -> MinecraftClient.getInstance().setScreen(new ShadersScreen(this))).width(310).build(), null
            );
        }
    }
}
