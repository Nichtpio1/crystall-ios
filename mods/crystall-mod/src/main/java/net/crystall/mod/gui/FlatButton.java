package net.crystall.mod.gui;

import net.crystall.mod.Paint;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.font.TextRenderer;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.gui.screen.narration.NarrationMessageBuilder;
import net.minecraft.client.gui.widget.PressableWidget;
import net.minecraft.client.gui.widget.TextWidget;
import net.minecraft.client.input.AbstractInput;
import net.minecraft.text.Text;
import net.minecraft.util.Identifier;

/** Crystall's own button: also with a picture and a second line */
public class FlatButton extends PressableWidget {
    private final Runnable work;
    private final Glow glow = new Glow();
    public boolean main;
    /** Text at the left edge instead of the middle */
    public boolean left;
    public Text second;
    public Identifier picture;

    public FlatButton(int x, int y, int w, int h, Text text, Runnable work) {
        super(x, y, w, h, text);
        this.work = work;
    }

    @Override
    public void onPress(AbstractInput input) {
        work.run();
    }

    @Override
    protected void drawIcon(DrawContext c, int mouseX, int mouseY, float delta) {
        Paint.button(c, getX(), getY(), getWidth(), getHeight(), glow.to(isHovered()), active, isFocused(), main, alpha);
        TextRenderer font = MinecraftClient.getInstance().textRenderer;
        int at = getX() + 8, color = Paint.fade(active ? Paint.TEXT : Paint.FAINT, alpha);
        if (picture != null) {
            int size = getHeight() - 8;
            c.drawTexture(net.minecraft.client.gl.RenderPipelines.GUI_TEXTURED, picture, getX() + 4, getY() + 4, 0, 0, size, size, size, size);
            at += size;
        }
        int room = getX() + getWidth() - 6 - at;
        if (second != null) {
            int y = getY() + (getHeight() - 20) / 2;
            c.drawText(font, TextWidget.trim(getMessage(), font, room), at, y, color, false);
            c.drawText(font, TextWidget.trim(second, font, room), at, y + 11, Paint.fade(main ? 0xFFE9DAF6 : Paint.SOFT, alpha), false);
        } else {
            var text = TextWidget.trim(getMessage(), font, room);
            c.drawText(font, text, left ? at : getX() + (getWidth() - font.getWidth(text)) / 2, getY() + (getHeight() - 8) / 2, color, false);
        }
    }

    @Override
    protected void appendClickableNarrations(NarrationMessageBuilder builder) {
        appendDefaultNarrations(builder);
    }

    /** Something that comes and goes within a tenth of a second */
    public static final class Glow {
        private float part;
        private long last;

        public float to(boolean on) {
            long now = System.nanoTime();
            float step = last == 0 ? 1 : Math.min(1, (now - last) / 110_000_000F);
            last = now;
            part = on ? Math.min(1, part + step) : Math.max(0, part - step);
            return part * part * (3 - 2 * part);
        }
    }
}
