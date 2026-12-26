package net.crystall.mod.mixin;

import java.time.LocalTime;
import java.time.format.DateTimeFormatter;
import net.crystall.mod.Config;
import net.minecraft.client.gui.hud.ChatHud;
import net.minecraft.text.Text;
import net.minecraft.util.Formatting;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.ModifyVariable;

@Mixin(ChatHud.class)
abstract class ChatHudMixin {
    @ModifyVariable(method = "addMessage(Lnet/minecraft/text/Text;Lnet/minecraft/network/message/MessageSignatureData;Lnet/minecraft/client/gui/hud/MessageIndicator;)V", at = @At("HEAD"), argsOnly = true)
    private Text crystall$time(Text message) {
        return Config.STAMPS.on() ? Text.empty().append(Text.literal(LocalTime.now().format(DateTimeFormatter.ofPattern("HH:mm")) + " ").formatted(Formatting.GRAY)).append(message) : message;
    }
}
