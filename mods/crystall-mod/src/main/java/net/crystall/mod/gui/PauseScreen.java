package net.crystall.mod.gui;

import java.util.ArrayList;
import java.util.List;
import net.crystall.mod.Crystall;
import net.crystall.mod.Paint;
import net.crystall.mod.Touch;
import net.crystall.mod.Words;
import net.crystall.mod.hud.Hud;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.gui.Element;
import net.minecraft.client.gui.screen.GameMenuScreen;
import net.minecraft.client.gui.widget.ClickableWidget;
import net.minecraft.client.gui.widget.TextWidget;
import net.minecraft.client.network.ServerInfo;
import net.minecraft.util.Util;

/** Minecraft's pause menu as a column at the left: the world stays in view. The buttons other mods add are there too. */
public final class PauseScreen extends GameMenuScreen {
    private int column;
    private int left;
    private long start;

    public PauseScreen() {
        super(true);
    }

    @Override
    protected void init() {
        super.init();
        if (start == 0) {
            start = Util.getMeasuringTimeMs();
        }
        List<ClickableWidget> all = new ArrayList<>();
        for (Element child : List.copyOf(children())) {
            if (child instanceof TextWidget) {
                remove(child);
            } else if (child instanceof ClickableWidget widget && (says(widget, "menu.sendFeedback") || says(widget, "menu.reportBugs") || says(widget, "menu.feedback"))) {
                remove(child); // They are on minecraft.net, the room is needed
            } else if (child instanceof ClickableWidget widget) {
                all.add(widget);
            }
        }
        if (all.isEmpty()) {
            return;
        }
        column = Math.min(Touch.on() ? 190 : 170, width - 40);
        left = 16 + Touch.inset(0);
        ClickableWidget first = all.removeFirst();
        ClickableWidget leave = all.isEmpty() ? null : all.removeLast();
        List<ClickableWidget> own = new ArrayList<>();
        own.add(new FlatButton(0, 0, 10, 20, Words.text("settings"), () -> client.setScreen(new SettingsScreen(this))));
        own.add(new FlatButton(0, 0, 10, 20, Words.text("hud"), () -> client.setScreen(new HudScreen(this))));
        if (Crystall.shaders(this) != null) {
            own.add(new FlatButton(0, 0, 10, 20, Words.text("shaders"), () -> client.setScreen(Crystall.shaders(this))));
        }
        own.forEach(this::addDrawableChild);

        List<List<ClickableWidget>> rows = new ArrayList<>();
        rows.add(List.of(first));
        // One below the other while there is room, otherwise two next to each other
        int each = all.size() + 3 <= (height - 60) / 22 ? 1 : 2;
        for (int i = 0; i < all.size(); i += each) {
            rows.add(all.subList(i, Math.min(all.size(), i + each)));
        }
        rows.add(own);
        if (leave != null) {
            rows.add(List.of(leave));
        }
        int pitch = Math.min(Touch.on() ? 27 : 24, (height - 56) / rows.size()), y = 44;
        for (List<ClickableWidget> row : rows) {
            int at = row.size() == 1 && row.getFirst() == leave ? Math.max(y, height - 32) : y;
            int wide = (column - 4 * (row.size() - 1)) / row.size(), x = left;
            for (ClickableWidget widget : row) {
                widget.setDimensionsAndPosition(widget == row.getLast() ? left + column - x : wide, Math.min(Touch.on() ? 23 : 20, pitch - 2), x, at);
                x += wide + 4;
            }
            y += pitch;
        }
    }

    private static boolean says(ClickableWidget widget, String key) {
        return widget.getMessage().getContent() instanceof net.minecraft.text.TranslatableTextContent t && t.getKey().equals(key);
    }

    @Override
    public void renderBackground(DrawContext c, int mouseX, int mouseY, float delta) {
        float in = Math.clamp((Util.getMeasuringTimeMs() - start) / 160F, 0, 1);
        c.fill(0, 0, width, height, Paint.fade(0x60100C15, in));
        Paint.round(c, left - 10, 6, column + 20, height - 12, 8, Paint.fade(0xE617131C, in));
        Paint.ring(c, left - 10, 6, column + 20, height - 12, 8, 0.5F, Paint.fade(Paint.EDGE, in));
        ServerInfo server = client.getCurrentServerEntry();
        String name = server != null ? server.name : client.getServer() != null ? client.getServer().getSaveProperties().getLevelName() : "";
        c.drawText(textRenderer, Paint.fit(net.minecraft.text.Text.literal(name), textRenderer, column), left, 17, Paint.fade(Paint.TEXT, in), false);
        c.drawText(textRenderer, Hud.day(client) + " · " + Hud.place(client), left, 29, Paint.fade(Paint.SOFT, in), false);
    }
}
