package net.crystall.mod;

import java.util.List;
import net.minecraft.client.font.TextRenderer;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.gui.tooltip.TooltipComponent;
import net.minecraft.item.ItemStack;
import net.minecraft.item.tooltip.TooltipData;

/** What is in a shulker box, as part of its tooltip */
public record BoxPreview(List<ItemStack> items) implements TooltipData, TooltipComponent {
    private int rows() {
        return Math.ceilDiv(items.size(), 9);
    }

    @Override
    public int getHeight(TextRenderer font) {
        return rows() * 18 + 6;
    }

    @Override
    public int getWidth(TextRenderer font) {
        return 9 * 18;
    }

    @Override
    public void drawItems(TextRenderer font, int x, int y, int width, int height, DrawContext c) {
        for (int i = 0; i < rows() * 9; i++) {
            int left = x + i % 9 * 18, top = y + 2 + i / 9 * 18;
            Paint.round(c, left, top, 17, 17, 2, 0x18FFFFFF);
            if (i < items.size() && !items.get(i).isEmpty()) {
                c.drawItemWithoutEntity(items.get(i), left, top);
                c.drawStackOverlay(font, items.get(i), left, top);
            }
        }
    }
}
