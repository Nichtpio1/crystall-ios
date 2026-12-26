package net.crystall.mod.mixin;

import java.util.List;
import java.util.Optional;
import net.crystall.mod.Look;
import net.minecraft.client.texture.NativeImage;
import net.minecraft.client.texture.SpriteContents;
import net.minecraft.client.texture.SpriteDimensions;
import net.minecraft.util.Identifier;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(SpriteContents.class)
abstract class SpriteContentsMixin {
    @Inject(method = "<init>(Lnet/minecraft/util/Identifier;Lnet/minecraft/client/texture/SpriteDimensions;Lnet/minecraft/client/texture/NativeImage;Ljava/util/Optional;Ljava/util/List;Ljava/util/Optional;)V", at = @At("RETURN"))
    private void crystall$dark(Identifier id, SpriteDimensions size, NativeImage image, Optional<?> animation, List<?> values, Optional<?> texture, CallbackInfo ci) {
        String path = id.getPath();
        if ((path.startsWith("container/") || path.startsWith("recipe_book/") || path.startsWith("advancements/")) && Look.dark(path)
            && Look.original(id.withPath(p -> "textures/gui/sprites/" + p + ".png"))) {
            Look.recolor(image, path);
        }
    }
}
