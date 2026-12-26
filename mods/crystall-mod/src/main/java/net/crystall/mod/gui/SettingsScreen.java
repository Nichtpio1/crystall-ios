package net.crystall.mod.gui;

import java.util.ArrayList;
import java.util.List;
import net.crystall.mod.Config;
import net.crystall.mod.Crystall;
import net.crystall.mod.Paint;
import net.crystall.mod.Words;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.gui.screen.Screen;
import net.minecraft.client.gui.screen.option.ControlsOptionsScreen;
import net.minecraft.client.option.KeyBinding;
import net.minecraft.text.Text;

/** Everything Crystall does, each with its switch */
public final class SettingsScreen extends Screen {
    private static final String[] PAGES = {"look", "play", "hud", "keys"};
    private static int page;
    private final Screen parent;
    private final List<Row> rows = new ArrayList<>();
    private int scroll;
    private boolean containers;

    public SettingsScreen(Screen parent) {
        super(Words.text("settings"));
        this.parent = parent;
        containers = Config.CONTAINERS.on();
    }

    private int side() {
        return Math.clamp(width / 5, 76, 120);
    }

    private int panelLeft() {
        return (width - panelWide()) / 2;
    }

    private int panelWide() {
        return Math.min(width - 24, 460);
    }

    @Override
    protected void init() {
        int x = panelLeft() + 10, y = 44;
        for (int i = 0; i < PAGES.length; i++) {
            int number = i;
            FlatButton button = addDrawableChild(new FlatButton(x, y, side() - 14, 20, Words.text(PAGES[i]), () -> {
                page = number;
                scroll = 0;
                clearAndInit();
            }));
            button.left = true;
            button.main = page == i;
            y += 24;
        }
        if (Crystall.shaders(this) != null) {
            addDrawableChild(new FlatButton(x, y, side() - 14, 20, Words.text("shaders"), () -> client.setScreen(Crystall.shaders(this)))).left = true;
        }
        addDrawableChild(new FlatButton(x, height - 42, side() - 14, 20, Words.text("done"), this::close));

        rows.clear();
        int at = panelLeft() + side() + 4, wide = panelWide() - side() - 14;
        switch (PAGES[page]) {
            case "look" -> Config.LOOK.forEach(s -> rows.add(new Row(at, wide, s)));
            case "play" -> Config.PLAY.forEach(s -> rows.add(new Row(at, wide, s)));
            case "hud" -> {
                for (net.crystall.mod.hud.Part part : net.crystall.mod.hud.Hud.PARTS) {
                    rows.add(new Row(at, wide, part.on));
                }
                addDrawableChild(new FlatButton(at, height - 42, wide, 20, Words.text("hud.edit"), () -> client.setScreen(new HudScreen(this)))).main = true;
            }
            default -> addDrawableChild(new FlatButton(at, height - 42, wide, 20, Text.translatable("controls.title"), () -> client.setScreen(new ControlsOptionsScreen(this, client.options))));
        }
        rows.forEach(this::addDrawableChild);
        place();
    }

    private int bottom() {
        return PAGES[page].equals("hud") || PAGES[page].equals("keys") ? height - 48 : height - 18;
    }

    private void place() {
        int all = rows.stream().mapToInt(Row::getHeight).sum() + 3 * rows.size(), room = bottom() - 44;
        scroll = Math.clamp(scroll, 0, Math.max(0, all - room));
        int y = 44 - scroll;
        for (Row row : rows) {
            row.setY(y);
            // Half a row at the edge is drawn cut off, but cannot be hit outside of the list
            row.visible = y + row.getHeight() > 44 && y < bottom();
            y += row.getHeight() + 3;
        }
    }

    @Override
    public boolean mouseScrolled(double x, double y, double sideways, double up) {
        scroll -= (int) (up * 16);
        place();
        return true;
    }

    @Override
    public boolean mouseDragged(net.minecraft.client.gui.Click click, double dx, double dy) {
        scroll -= (int) Math.round(dy);
        place();
        return super.mouseDragged(click, dx, dy);
    }

    @Override
    public void renderBackground(DrawContext c, int mouseX, int mouseY, float delta) {
        super.renderBackground(c, mouseX, mouseY, delta);
        int x = panelLeft(), wide = panelWide();
        Paint.round(c, x, 10, wide, height - 20, 9, 0xF217131C);
        Paint.ring(c, x, 10, wide, height - 20, 9, 0.5F, Paint.EDGE);
        c.drawText(textRenderer, "Crystall", x + 16, 25, Paint.TEXT, false);
        c.drawText(textRenderer, Words.of(PAGES[page]), x + side() + 8, 25, Paint.SOFT, false);
        if (PAGES[page].equals("keys")) {
            int y = 48;
            for (KeyBinding key : Crystall.ALL) {
                c.drawText(textRenderer, Text.translatable(key.getId()), x + side() + 8, y, Paint.TEXT, false);
                Text name = key.isUnbound() ? Words.text("key.none") : key.getBoundKeyLocalizedText();
                c.drawText(textRenderer, name, x + wide - 14 - textRenderer.getWidth(name), y, key.isUnbound() ? Paint.FAINT : Paint.ACCENT_LIGHT, false);
                y += 18;
            }
            c.drawWrappedText(textRenderer, Words.text("keys.hint"), x + side() + 8, y + 4, wide - side() - 22, Paint.FAINT, false);
        }
    }

    @Override
    public void close() {
        client.setScreen(parent);
        if (containers != Config.CONTAINERS.on()) {
            client.reloadResources();  // they are recoloured while they load
        }
    }

    /** One setting: name, a line about it, the switch */
    private final class Row extends FlatButton {
        private final Config.Switch what;
        private final Glow warm = new Glow(), moved = new Glow();

        Row(int x, int wide, Config.Switch what) {
            super(x, 0, wide, 30, Words.text(what.id), what::flip);
            this.what = what;
            if (Words.of(what.id + ".more").equals(what.id + ".more")) {
                setHeight(22);
            }
        }

        @Override
        public boolean isMouseOver(double x, double y) {
            return y >= 44 && y < bottom() && super.isMouseOver(x, y);
        }

        @Override
        public boolean mouseClicked(net.minecraft.client.gui.Click click, boolean twice) {
            return click.y() >= 44 && click.y() < bottom() && super.mouseClicked(click, twice);
        }

        @Override
        protected void drawIcon(DrawContext c, int mouseX, int mouseY, float delta) {
            c.enableScissor(getX(), 44, getX() + getWidth(), bottom());
            boolean over = isHovered() && mouseY >= 44 && mouseY < bottom();
            Paint.round(c, getX(), getY(), getWidth(), getHeight(), 5, Paint.mix(Paint.PANEL, Paint.BUTTON, warm.to(over)));
            if (isFocused()) {
                Paint.ring(c, getX(), getY(), getWidth(), getHeight(), 5, 1, Paint.ACCENT_LIGHT);
            }
            int room = getWidth() - 50;
            c.drawText(textRenderer, net.minecraft.client.gui.widget.TextWidget.trim(getMessage(), textRenderer, room), getX() + 8, getY() + (getHeight() == 30 ? 6 : 7), Paint.TEXT, false);
            if (getHeight() == 30) {
                c.drawText(textRenderer, net.minecraft.client.gui.widget.TextWidget.trim(Words.text(what.id + ".more"), textRenderer, room), getX() + 8, getY() + 17, Paint.FAINT, false);
            }
            Paint.toggle(c, getX() + getWidth() - 32, getY() + (getHeight() - 13) / 2F, moved.to(what.on()));
            c.disableScissor();
        }
    }
}
