package net.crystall.mod.mixin;

import java.util.List;
import java.util.Optional;
import net.crystall.mod.BoxPreview;
import net.crystall.mod.Config;
import net.minecraft.component.DataComponentTypes;
import net.minecraft.component.type.ContainerComponent;
import net.minecraft.item.ItemStack;
import net.minecraft.item.tooltip.TooltipData;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

@Mixin(ItemStack.class)
abstract class ItemStackMixin {
    @Inject(method = "getTooltipData", at = @At("RETURN"), cancellable = true)
    private void crystall$box(CallbackInfoReturnable<Optional<TooltipData>> info) {
        if (info.getReturnValue().isEmpty() && Config.SHULKER.on()) {
            ContainerComponent box = ((ItemStack) (Object) this).get(DataComponentTypes.CONTAINER);
            List<ItemStack> items = box == null ? List.of() : box.stream().toList();
            if (items.stream().anyMatch(i -> !i.isEmpty())) {
                info.setReturnValue(Optional.of(new BoxPreview(items)));
            }
        }
    }
}
