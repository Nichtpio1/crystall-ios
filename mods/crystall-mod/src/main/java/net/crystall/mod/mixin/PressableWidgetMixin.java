package net.crystall.mod.mixin;

import java.util.function.Supplier;
import net.crystall.mod.Config;
import net.crystall.mod.Look;
import net.crystall.mod.Paint;
import net.crystall.mod.gui.FlatButton;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.gui.widget.ClickableWidget;
import net.minecraft.client.gui.widget.PressableWidget;
import net.minecraft.util.Identifier;
import net.minecraft.text.Text;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

import org.spongepowered.asm.mixin.Shadow;
import org.spongepowered.asm.mixin.Unique;

/** Buttons get lighter and darker softly */
@Mixin(PressableWidget.class)
abstract class PressableWidgetMixin extends ClickableWidget {
    @Unique
    private static final Identifier CRYSTALL_FILE = Identifier.ofVanilla("textures/gui/sprites/widget/button.png");
    @Unique
    private final FlatButton.Glow crystall$glow = new FlatButton.Glow();
    @Shadow
    private Supplier<Boolean> focusOverride;

    PressableWidgetMixin(int x, int y, int width, int height, Text message) {
        super(x, y, width, height, message);
    }

    @Inject(method = "drawButton", at = @At("HEAD"), cancellable = true)
    private void crystall$button(DrawContext context, CallbackInfo ci) {
        if (Config.WIDGETS.on() && Look.original(CRYSTALL_FILE)) {
            boolean lit = focusOverride != null ? focusOverride.get() : isHovered();
            Paint.button(context, getX(), getY(), getWidth(), getHeight(), crystall$glow.to(lit), active, isFocused(), false, alpha);
            ci.cancel();
        }
    }
}
