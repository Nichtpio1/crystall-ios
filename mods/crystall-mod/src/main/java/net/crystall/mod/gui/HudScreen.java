package net.crystall.mod.gui;

import net.crystall.mod.Paint;
import net.crystall.mod.Words;
import net.crystall.mod.hud.Hud;
import net.crystall.mod.hud.Part;
import net.minecraft.client.gui.Click;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.gui.screen.Screen;

/** Drag the parts of the HUD where they should be */
public final class HudScreen extends Screen {
    private final Screen parent;
    private Part held;
    private double grabX;
    private double grabY;
    private boolean moved;

    public HudScreen(Screen parent) {
        super(Words.text("hud.edit"));
        this.parent = parent;
    }

    @Override
    protected void init() {
        int y = height / 2 + 4;
        addDrawableChild(new FlatButton(width / 2 - 82, y, 80, 20, Words.text("reset"), () -> Hud.PARTS.forEach(Part::reset)));
        addDrawableChild(new FlatButton(width / 2 + 2, y, 80, 20, Words.text("done"), this::close)).main = true;
    }

    @Override
    public void renderBackground(DrawContext c, int mouseX, int mouseY, float delta) {
        c.fill(0, 0, width, height, 0x70100C15);
        c.drawCenteredTextWithShadow(textRenderer, Words.text("hud.hint"), width / 2, height / 2 - 14, Paint.TEXT);
        for (Part part : Hud.PARTS) {
            boolean on = part.on.on();
            int x = part.x(width), y = part.y(height), w = part.wide(client), h = part.tall(client);
            part.draw(c, client, x, y, on ? 1 : 0.35F);
            boolean over = part == held || held == null && inside(part, mouseX, mouseY);
            Paint.ring(c, x - 1, y - 1, w + 2, h + 2, 4, over ? 1 : 0.5F, over ? Paint.ACCENT_LIGHT : on ? 0x80FFFFFF : 0x40FFFFFF);
        }
    }

    private boolean inside(Part part, double x, double y) {
        int left = part.x(width), top = part.y(height);
        return x >= left - 2 && x <= left + part.wide(client) + 2 && y >= top - 2 && y <= top + part.tall(client) + 2;
    }

    @Override
    public boolean mouseClicked(Click click, boolean twice) {
        if (super.mouseClicked(click, twice)) {
            return true;
        }
        for (Part part : Hud.PARTS.reversed()) {
            if (inside(part, click.x(), click.y())) {
                held = part;
                grabX = click.x() - part.x(width);
                grabY = click.y() - part.y(height);
                moved = false;
                return true;
            }
        }
        return false;
    }

    @Override
    public boolean mouseDragged(Click click, double dx, double dy) {
        if (held == null) {
            return super.mouseDragged(click, dx, dy);
        }
        double x = click.x() - grabX, y = click.y() - grabY;
        if (moved || Math.abs(x - held.x(width)) + Math.abs(y - held.y(height)) > 3) {
            moved = true;
            held.move(x, y, width, height);
        }
        return true;
    }

    @Override
    public boolean mouseReleased(Click click) {
        if (held != null) {
            if (moved) {
                held.on(true);
                held.keep();
            } else {
                held.on.flip();
            }
            held = null;
            return true;
        }
        return super.mouseReleased(click);
    }

    @Override
    public boolean shouldPause() {
        return parent != null;
    }

    @Override
    public void close() {
        client.setScreen(parent);
    }
}
