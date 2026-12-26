package net.crystall.mod.mixin;

import net.crystall.mod.Words;
import net.minecraft.client.resource.language.TranslationStorage;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

@Mixin(TranslationStorage.class)
abstract class TranslationStorageMixin {
    @Inject(method = "get", at = @At("HEAD"), cancellable = true)
    private void crystall$word(String key, String fallback, CallbackInfoReturnable<String> info) {
        String word = key.contains("crystall.") ? Words.lookup(key) : null;
        if (word != null) {
            info.setReturnValue(word);
        }
    }

    @Inject(method = "hasTranslation", at = @At("HEAD"), cancellable = true)
    private void crystall$known(String key, CallbackInfoReturnable<Boolean> info) {
        if (key.contains("crystall.") && Words.lookup(key) != null) {
            info.setReturnValue(true);
        }
    }
}
