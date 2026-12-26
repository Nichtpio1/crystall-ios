package net.crystall.mod.hud;

import java.util.ArrayList;
import java.util.List;
import net.crystall.mod.Config;
import net.crystall.mod.Paint;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gui.DrawContext;

/** One part of the HUD. Its place is kept as a share of the free space, so it fits every screen. */
public abstract class Part {
    static final List<Config.Switch> SWITCHES = new ArrayList<>();
    public final Config.Switch on;
    private final float usualX;
    private final float usualY;
    private float x;
    private float y;

    Part(String id, boolean usual, float x, float y) {
        on = Config.part(SWITCHES, "hud." + id, usual);
        usualX = x;
        usualY = y;
        this.x = Config.number(on.id + ".x", x);
        this.y = Config.number(on.id + ".y", y);
    }

    public abstract int wide(MinecraftClient client);

    public abstract int tall(MinecraftClient client);

    /** clear: 1 as in the game, less while it is switched off in the editor */
    public abstract void draw(DrawContext c, MinecraftClient client, int x, int y, float clear);

    public int x(int width) {
        return 4 + Math.round(x * Math.max(0, width - 8 - wide(MinecraftClient.getInstance())));
    }

    public int y(int height) {
        return 4 + Math.round(y * Math.max(0, height - 8 - tall(MinecraftClient.getInstance())));
    }

    public void move(double left, double top, int width, int height) {
        MinecraftClient client = MinecraftClient.getInstance();
        x = share(left, width - 8 - wide(client));
        y = share(top, height - 8 - tall(client));
    }

    private static float share(double at, int room) {
        return room <= 0 ? 0 : (float) Math.clamp((at - 4) / room, 0, 1);
    }

    public void on(boolean value) {
        if (on.on() != value) {
            on.flip();
        }
    }

    public void keep() {
        Config.set(on.id + ".x", "" + x);
        Config.set(on.id + ".y", "" + y);
    }

    public void reset() {
        x = usualX;
        y = usualY;
        Config.set(on.id + ".x", null);
        Config.set(on.id + ".y", null);
        Config.set(on.id, null);
    }

    static void plate(DrawContext c, int x, int y, int w, int h, float clear) {
        Paint.round(c, x, y, w, h, 4, Paint.fade(0xA0140F19, clear));
    }

    /** A line or more of text on a plate */
    abstract static class Lines extends Part {
        Lines(String id, boolean usual, float x, float y) {
            super(id, usual, x, y);
        }

        abstract List<String> lines(MinecraftClient client);

        @Override
        public int wide(MinecraftClient client) {
            return lines(client).stream().mapToInt(client.textRenderer::getWidth).max().orElse(0) + 10;
        }

        @Override
        public int tall(MinecraftClient client) {
            return lines(client).size() * 10 + 6;
        }

        @Override
        public void draw(DrawContext c, MinecraftClient client, int x, int y, float clear) {
            List<String> lines = lines(client);
            if (lines.isEmpty()) {
                return;
            }
            plate(c, x, y, wide(client), tall(client), clear);
            for (int i = 0; i < lines.size(); i++) {
                c.drawText(client.textRenderer, lines.get(i), x + 5, y + 4 + i * 10, Paint.fade(i == 0 ? Paint.TEXT : Paint.SOFT, clear), false);
            }
        }
    }
}
