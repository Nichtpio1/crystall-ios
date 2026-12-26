package net.crystall.mod.mixin;

import net.crystall.mod.Look;
import net.minecraft.client.texture.TextureContents;
import net.minecraft.resource.ResourceManager;
import net.minecraft.util.Identifier;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

@Mixin(TextureContents.class)
abstract class TextureContentsMixin {
    @Inject(method = "load", at = @At("RETURN"))
    private static void crystall$dark(ResourceManager manager, Identifier id, CallbackInfoReturnable<TextureContents> info) {
        if (id.getPath().startsWith("textures/gui/") && Look.dark(id.getPath()) && Look.original(id)) {
            Look.recolor(info.getReturnValue().image(), id.getPath());
        }
    }
}
