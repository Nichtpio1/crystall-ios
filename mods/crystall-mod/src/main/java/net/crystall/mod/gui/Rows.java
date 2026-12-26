package net.crystall.mod.gui;

import java.util.function.BooleanSupplier;
import java.util.function.Consumer;
import java.util.function.IntConsumer;
import java.util.function.IntFunction;
import java.util.function.IntSupplier;
import net.crystall.mod.Paint;
import net.crystall.mod.Words;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.font.TextRenderer;
import net.minecraft.client.gui.Click;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.input.AbstractInput;
import net.minecraft.client.input.KeyInput;
import org.lwjgl.glfw.GLFW;

/** The lines of the settings: a switch, a slider, a choice, or something that opens */
final class Rows {
    private Rows() {
    }

    abstract static class Row extends FlatButton {
        /** The list's edges: outside of them nothing is drawn or hit */
        int top, bottom;
        private final Glow warm = new Glow();
        final String more;

        Row(String id, int height) {
            super(0, 0, 100, height, Words.text(id), () -> {
            });
            more = Words.of(id + ".more").equals(id + ".more") ? null : Words.of(id + ".more");
        }

        static int tall(String id) {
            return Words.of(id + ".more").equals(id + ".more") ? 24 : 32;
        }

        /** How much the text has to leave free at the right */
        abstract int room();

        abstract void rest(DrawContext c, TextRenderer font, int mouseX, int mouseY);

        @Override
        public boolean isMouseOver(double x, double y) {
            return y >= top && y < bottom && super.isMouseOver(x, y);
        }

        @Override
        public boolean mouseClicked(Click click, boolean twice) {
            return click.y() >= top && click.y() < bottom && super.mouseClicked(click, twice);
        }

        @Override
        protected void drawIcon(DrawContext c, int mouseX, int mouseY, float delta) {
            TextRenderer font = MinecraftClient.getInstance().textRenderer;
            c.enableScissor(getX(), top, getX() + getWidth(), bottom);
            boolean over = isHovered() && mouseY >= top && mouseY < bottom;
            Paint.round(c, getX(), getY(), getWidth(), getHeight(), 5, Paint.mix(Paint.PANEL, Paint.BUTTON, warm.to(over)));
            if (isFocused() && MinecraftClient.getInstance().getNavigationType().isKeyboard()) {
                Paint.ring(c, getX(), getY(), getWidth(), getHeight(), 5, 1, Paint.ACCENT_LIGHT);
            }
            int wide = getWidth() - 16 - room();
            c.drawText(font, Paint.fit(getMessage(), font, wide), getX() + 8, getY() + (more == null && !(this instanceof Slide) ? (getHeight() - 8) / 2 : 6), Paint.TEXT, false);
            if (more != null) {
                c.drawText(font, Paint.fit(net.minecraft.text.Text.literal(more), font, wide), getX() + 8, getY() + 18, Paint.FAINT, false);
            }
            rest(c, font, mouseX, mouseY);
            c.disableScissor();
        }
    }

    static final class Toggle extends Row {
        private final BooleanSupplier on;
        private final Consumer<Boolean> set;
        private final Glow moved = new Glow();

        Toggle(String id, BooleanSupplier on, Consumer<Boolean> set) {
            super(id, tall(id));
            this.on = on;
            this.set = set;
        }

        @Override
        public void onPress(AbstractInput input) {
            set.accept(!on.getAsBoolean());
        }

        @Override
        int room() {
            return 30;
        }

        @Override
        void rest(DrawContext c, TextRenderer font, int mouseX, int mouseY) {
            Paint.toggle(c, getX() + getWidth() - 32, getY() + (getHeight() - 13) / 2F, moved.to(on.getAsBoolean()));
        }
    }

    /** Opens something */
    static final class Go extends Row {
        private final Runnable work;

        Go(String id, Runnable work) {
            super(id, tall(id));
            this.work = work;
        }

        @Override
        public void onPress(AbstractInput input) {
            work.run();
        }

        @Override
        int room() {
            return 14;
        }

        @Override
        void rest(DrawContext c, TextRenderer font, int mouseX, int mouseY) {
            float x = getX() + getWidth() - 16, y = getY() + getHeight() / 2F;
            Paint.line(c, x, y - 4, x + 4, y, 1, Paint.SOFT);
            Paint.line(c, x + 4, y, x, y + 4, 1, Paint.SOFT);
        }
    }

    /** One of a few: all of them side by side when there is room, otherwise the next one with every tap */
    static final class Pick extends Row {
        private final String[] names;
        private final IntSupplier get;
        private final IntConsumer set;
        private final int part;

        Pick(String id, String[] names, IntSupplier get, IntConsumer set) {
            super(id, tall(id) + 20);
            this.names = names;
            this.get = get;
            this.set = set;
            part = tall(id);
        }

        @Override
        int room() {
            return 0;
        }

        private float each() {
            return (getWidth() - 16F) / names.length;
        }

        @Override
        public void onClick(Click click, boolean twice) {
            if (click.y() >= getY() + part - 4) {
                set.accept(Math.clamp((int) ((click.x() - getX() - 8) / each()), 0, names.length - 1));
            }
        }

        @Override
        public void onPress(AbstractInput input) {
            set.accept((get.getAsInt() + 1) % names.length);
        }

        @Override
        void rest(DrawContext c, TextRenderer font, int mouseX, int mouseY) {
            float x = getX() + 8, y = getY() + part - 3;
            Paint.round(c, x, y, getWidth() - 16, 18, 5, Paint.DEEP);
            int now = get.getAsInt();
            for (int i = 0; i < names.length; i++) {
                float at = x + i * each();
                if (i == now) {
                    Paint.round(c, at + 1, y + 1, each() - 2, 16, 4, Paint.ACCENT);
                }
                var text = Paint.fit(net.minecraft.text.Text.literal(names[i]), font, (int) each() - 4);
                c.drawText(font, text, Math.round(at + (each() - font.getWidth(text)) / 2), Math.round(y + 5), i == now ? Paint.TEXT : Paint.SOFT, false);
            }
        }
    }

    /** From least to most. Set while it moves, or only at the end when that is a lot of work */
    static final class Slide extends Row {
        private final int least, most, step;
        private final boolean late;
        private final IntSupplier get;
        private final IntConsumer set;
        private final IntFunction<String> say;
        private int now;
        private boolean moving;

        Slide(String id, int least, int most, int step, boolean late, IntSupplier get, IntConsumer set, IntFunction<String> say) {
            super(id, tall(id) + 14);
            this.least = least;
            this.most = most;
            this.step = step;
            this.late = late;
            this.get = get;
            this.set = set;
            this.say = say;
            now = get.getAsInt();
        }

        private int value() {
            return moving ? now : Math.clamp(get.getAsInt(), least, most);
        }

        private void to(double x) {
            double part = Math.clamp((x - getX() - 14) / (getWidth() - 28), 0, 1);
            int next = Math.min(most, least + (int) Math.round(part * (most - least) / step) * step);
            if (next != now) {
                now = next;
                if (!late) {
                    set.accept(now);
                }
            }
        }

        @Override
        public void onClick(Click click, boolean twice) {
            now = value();
            moving = true;
            // Beside the line: the finger wants to scroll, or missed
            if (click.y() > getY() + getHeight() - 20) {
                to(click.x());
            }
        }

        @Override
        protected void onDrag(Click click, double dx, double dy) {
            to(click.x());
        }

        @Override
        public void onRelease(Click click) {
            if (moving) {
                moving = false;
                if (late && now != get.getAsInt()) {
                    set.accept(now);
                }
            }
        }

        @Override
        public boolean keyPressed(KeyInput input) {
            int by = input.key() == GLFW.GLFW_KEY_RIGHT ? step : input.key() == GLFW.GLFW_KEY_LEFT ? -step : 0;
            if (by == 0) {
                return false;
            }
            set.accept(Math.clamp(value() + by, least, most));
            return true;
        }

        @Override
        int room() {
            return 60;
        }

        @Override
        void rest(DrawContext c, TextRenderer font, int mouseX, int mouseY) {
            String text = say.apply(value());
            c.drawText(font, text, getX() + getWidth() - 10 - font.getWidth(text), getY() + 6, Paint.ACCENT_LIGHT, false);
            float x = getX() + 14, wide = getWidth() - 28, y = getY() + getHeight() - 10, part = (value() - least) / (float) (most - least);
            Paint.round(c, x - 2, y - 1.5F, wide + 4, 3, 1.5F, Paint.DEEP);
            Paint.round(c, x - 2, y - 1.5F, 2 + wide * part, 3, 1.5F, Paint.ACCENT);
            Paint.round(c, x + wide * part - 4.5F, y - 4.5F, 9, 9, 4.5F, 0xFFFFFFFF);
        }
    }
}
