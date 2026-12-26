package net.crystall.mod.mixin;

import java.util.Arrays;
import net.crystall.mod.Crystall;
import net.minecraft.client.option.GameOptions;
import net.minecraft.client.option.KeyBinding;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(GameOptions.class)
abstract class GameOptionsMixin {
    @Inject(method = "load", at = @At("HEAD"))
    private void crystall$keys(CallbackInfo ci) {
        GameOptions options = (GameOptions) (Object) this;
        if (!Arrays.asList(options.allKeys).contains(Crystall.ZOOM)) {
            KeyBinding[] all = Arrays.copyOf(options.allKeys, options.allKeys.length + Crystall.ALL.length);
            System.arraycopy(Crystall.ALL, 0, all, options.allKeys.length, Crystall.ALL.length);
            options.allKeys = all;
        }
    }
}
