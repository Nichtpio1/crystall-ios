package net.crystall.mod.gui;

import java.util.function.BooleanSupplier;
import net.crystall.mod.Paint;
import net.crystall.mod.Words;
import net.minecraft.client.gui.DrawContext;

/** A square button with a drawn sign */
public final class IconButton extends FlatButton {
    public enum Icon { CLOSE, TAKE, MOVE, HALF, THROW }

    private final Icon icon;
    private final BooleanSupplier chosen;
    private final Glow glow = new Glow();

    public IconButton(int x, int y, int size, Icon icon, String word, BooleanSupplier chosen, Runnable work) {
        super(x, y, size, size, Words.text(word), work);
        this.icon = icon;
        this.chosen = chosen;
    }

    @Override
    protected void drawIcon(DrawContext c, int mouseX, int mouseY, float delta) {
        Paint.button(c, getX(), getY(), getWidth(), getHeight(), glow.to(isHovered()), active, isFocused(), chosen.getAsBoolean(), alpha);
        float s = getWidth() * 0.5F, x = getX() + (getWidth() - s) / 2, y = getY() + (getHeight() - s) / 2, w = s * 0.13F;
        int color = Paint.TEXT;
        switch (icon) {
            case CLOSE -> {
                Paint.line(c, x + s * 0.1F, y + s * 0.1F, x + s * 0.9F, y + s * 0.9F, w, color);
                Paint.line(c, x + s * 0.9F, y + s * 0.1F, x + s * 0.1F, y + s * 0.9F, w, color);
            }
            // One item
            case TAKE -> Paint.ring(c, x + s * 0.08F, y + s * 0.08F, s * 0.84F, s * 0.84F, s * 0.16F, w, color);
            // From one side to the other
            case MOVE -> {
                arrow(c, x, y + s * 0.28F, x + s, y + s * 0.28F, s * 0.22F, w, color);
                arrow(c, x + s, y + s * 0.74F, x, y + s * 0.74F, s * 0.22F, w, color);
            }
            // One item, half of it filled
            case HALF -> {
                Paint.ring(c, x + s * 0.08F, y + s * 0.08F, s * 0.84F, s * 0.84F, s * 0.16F, w, color);
                c.enableScissor((int) x, Math.round(y + s / 2), (int) Math.ceil(x + s), (int) Math.ceil(y + s));
                Paint.round(c, x + s * 0.08F, y + s * 0.08F, s * 0.84F, s * 0.84F, s * 0.16F, color);
                c.disableScissor();
            }
            // Down, out of the box
            case THROW -> {
                arrow(c, x + s / 2, y + s * 0.05F, x + s / 2, y + s * 0.72F, s * 0.26F, w, color);
                Paint.line(c, x + s * 0.08F, y + s * 0.93F, x + s * 0.92F, y + s * 0.93F, w, color);
            }
        }
    }

    private static void arrow(DrawContext c, float x0, float y0, float x1, float y1, float head, float wide, int color) {
        float far = (float) Math.hypot(x1 - x0, y1 - y0), a = (x1 - x0) / far * head, b = (y1 - y0) / far * head;
        Paint.line(c, x0, y0, x1, y1, wide, color);
        Paint.line(c, x1, y1, x1 - a - b, y1 - b + a, wide, color);
        Paint.line(c, x1, y1, x1 - a + b, y1 - b - a, wide, color);
    }
}
