package net.crystall.mod.mixin;

import net.minecraft.client.gui.screen.ingame.HandledScreen;
import net.minecraft.screen.slot.Slot;
import net.minecraft.screen.slot.SlotActionType;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.gen.Accessor;
import org.spongepowered.asm.mixin.gen.Invoker;

@Mixin(HandledScreen.class)
public interface HandledScreenAccess {
    @Accessor("backgroundWidth")
    int crystall$wide();

    @Accessor("backgroundHeight")
    int crystall$tall();

    @Invoker("getSlotAt")
    Slot crystall$slotAt(double x, double y);

    @Invoker("onMouseClick")
    void crystall$click(Slot slot, int id, int button, SlotActionType what);
}
