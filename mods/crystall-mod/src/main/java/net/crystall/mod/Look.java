package net.crystall.mod;

import java.util.Map;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.texture.NativeImage;
import net.minecraft.util.Identifier;

/** Draws Minecraft's own menu pictures in Crystall's look, as long as no resource pack brings others. */
public final class Look {
    private static final Map<Identifier, Boolean> ORIGINAL = new java.util.concurrent.ConcurrentHashMap<>();

    /** A message is being drawn that has dark words on a light ground without the mod */
    public static boolean toast;
    /** Where the slider being drawn begins */
    private static int slider;

    private Look() {
    }

    /** Resource packs were loaded again */
    public static void forget() {
        ORIGINAL.clear();
    }

    /** Whether this picture comes from Minecraft itself */
    public static boolean original(Identifier file) {
        return ORIGINAL.computeIfAbsent(file, f -> MinecraftClient.getInstance().getResourceManager().getResource(f)
            .map(r -> r.getPack().getId().equals("vanilla")).orElse(false));
    }

    private static boolean ours(Identifier sprite) {
        return original(sprite.withPath(p -> "textures/gui/sprites/" + p + ".png"));
    }

    /** true: this was drawn, Minecraft's picture is not needed */
    public static boolean paint(DrawContext c, Identifier id, int x, int y, int w, int h, int color) {
        if (!id.getNamespace().equals("minecraft")) {
            return false;
        }
        String name = id.getPath();
        boolean hud = name.startsWith("hud/");
        if (!(hud ? Config.HOTBAR : Config.WIDGETS).on()) {
            return false;
        }
        float alpha = (color >>> 24) / 255F;
        switch (name) {
            case "widget/button", "widget/button_highlighted", "widget/button_disabled",
                 "widget/slider", "widget/slider_highlighted", "widget/slider_handle", "widget/slider_handle_highlighted",
                 "widget/text_field", "widget/text_field_highlighted",
                 "widget/checkbox", "widget/checkbox_highlighted", "widget/checkbox_selected", "widget/checkbox_selected_highlighted",
                 "widget/tab", "widget/tab_highlighted", "widget/tab_selected", "widget/tab_selected_highlighted",
                 "widget/scroller", "widget/scroller_background", "tooltip/background", "tooltip/frame", "popup/background",
                 "toast/advancement", "toast/system", "toast/now_playing", "toast/recipe", "toast/tutorial",
                 "container/slot_highlight_back", "container/slot_highlight_front",
                 "hud/hotbar", "hud/hotbar_selection", "hud/hotbar_offhand_left", "hud/hotbar_offhand_right",
                 "hud/experience_bar_background", "hud/experience_bar_progress" -> {
                if (!ours(id)) {
                    return false;
                }
            }
            default -> {
                return false;
            }
        }
        boolean lit = name.endsWith("_highlighted");
        switch (name) {
            case "widget/button", "widget/button_highlighted" -> Paint.button(c, x, y, w, h, lit ? 1 : 0, true, false, false, alpha);
            case "widget/button_disabled" -> Paint.button(c, x, y, w, h, 0, false, false, false, alpha);
            case "widget/slider", "widget/slider_highlighted" -> {
                slider = x;
                Paint.round(c, x, y, w, h, 4, Paint.fade(lit ? 0xFF2A2333 : Paint.PANEL, alpha));
                Paint.ring(c, x, y, w, h, 4, 0.5F, Paint.fade(Paint.EDGE, alpha));
            }
            // Filled up to the value: a knob would cover the words
            case "widget/slider_handle", "widget/slider_handle_highlighted" -> {
                Paint.round(c, slider + 1, y + 1, x + w - slider - 2, h - 2, 3.5F, Paint.fade(lit ? 0xFF7440A6 : 0xFF5F3589, alpha));
                Paint.round(c, x + w - 4, y + 4, 1.5F, h - 8, 0.75F, Paint.fade(0xD0FFFFFF, alpha));
            }
            case "widget/text_field", "widget/text_field_highlighted" -> {
                Paint.round(c, x, y, w, h, 4, Paint.fade(Paint.DEEP, alpha));
                Paint.ring(c, x, y, w, h, 4, lit ? 1 : 0.5F, Paint.fade(lit ? Paint.ACCENT_LIGHT : 0x40FFFFFF, alpha));
            }
            case "widget/checkbox", "widget/checkbox_highlighted" -> {
                Paint.round(c, x, y, w, h, 4, Paint.fade(Paint.DEEP, alpha));
                Paint.ring(c, x, y, w, h, 4, lit ? 1 : 0.5F, Paint.fade(lit ? Paint.ACCENT_LIGHT : 0x60FFFFFF, alpha));
            }
            case "widget/checkbox_selected", "widget/checkbox_selected_highlighted" -> {
                Paint.round(c, x, y, w, h, 4, Paint.fade(lit ? Paint.ACCENT_LIGHT : Paint.ACCENT, alpha));
                Paint.tick(c, x, y, Math.min(w, h), Paint.fade(0xFFFFFFFF, alpha));
            }
            case "widget/tab", "widget/tab_highlighted" -> Paint.round(c, x + 1, y + 3, w - 2, h - 5, 4, lit ? Paint.BUTTON_LIGHT : 0xB0322A3D);
            case "widget/tab_selected", "widget/tab_selected_highlighted" -> {
                Paint.round(c, x + 1, y + 3, w - 2, h - 5, 4, Paint.BUTTON_LIGHT);
                Paint.round(c, x + w / 2F - 12, y + h - 4, 24, 2, 1, Paint.ACCENT_LIGHT);
            }
            case "widget/scroller" -> Paint.round(c, x + 1, y + 1, w - 2, h - 2, 2, 0xFF6B5C80);
            case "widget/scroller_background" -> Paint.round(c, x + 1, y + 1, w - 2, h - 2, 2, 0x50000000);
            case "tooltip/background" -> Paint.round(c, x + 7, y + 7, w - 14, h - 14, 4, 0xF217131C);
            case "tooltip/frame" -> Paint.ring(c, x + 7, y + 7, w - 14, h - 14, 4, 0.5F, 0x50FFFFFF);
            case "popup/background" -> {
                Paint.round(c, x, y, w, h, 7, Paint.PANEL);
                Paint.ring(c, x, y, w, h, 7, 0.5F, Paint.EDGE);
            }
            case "toast/advancement", "toast/system", "toast/now_playing", "toast/recipe", "toast/tutorial" -> {
                Paint.round(c, x + 1, y + 1, w - 2, h - 2, 5, 0xF2231D2C);
                Paint.ring(c, x + 1, y + 1, w - 2, h - 2, 5, 0.5F, Paint.EDGE);
            }
            case "container/slot_highlight_back" -> {
            }
            case "container/slot_highlight_front" -> Paint.round(c, x + 3, y + 3, w - 6, h - 6, 3, 0x40FFFFFF);
            case "hud/hotbar" -> {
                Paint.round(c, x, y, w, h, 5, 0xB0140F19);
                for (int i = 0; i < 9; i++) {
                    Paint.round(c, x + 2 + i * 20, y + 2, 18, 18, 3, 0x1CFFFFFF);
                }
            }
            case "hud/hotbar_selection" -> {
                Paint.round(c, x + 3, y + 3, 18, 18, 3, 0x30FFFFFF);
                Paint.ring(c, x + 2, y + 2, 20, 20, 4, 1, 0xFFF6F2FA);
            }
            case "hud/hotbar_offhand_left", "hud/hotbar_offhand_right" -> {
                int at = name.endsWith("left") ? x : x + 7;
                Paint.round(c, at, y + 1, 22, 22, 5, 0xB0140F19);
                Paint.round(c, at + 2, y + 3, 18, 18, 3, 0x1CFFFFFF);
            }
            case "hud/experience_bar_background" -> Paint.round(c, x, y + 1, w, 3, 1.5F, 0xB0140F19);
            case "hud/experience_bar_progress" -> Paint.round(c, x, y + 1, w, 3, 1.5F, 0xFF7CD84A);
            default -> {
            }
        }
        return true;
    }

    /** The grey of Minecraft's inventories and what it becomes. Other colours stay as they are. */
    private static final int[] FROM = {0, 55, 85, 139, 198, 219, 255};
    private static final int[] TO = {0x0D0B10, 0x15111A, 0x18141E, 0x18141E, 0x2A2334, 0x332B3F, 0x3B3248};

    public static boolean dark(String path) {
        return Config.CONTAINERS.on() && (path.contains("container/") || path.contains("recipe_book") || path.contains("advancements/window") || path.contains("advancements/tab_"))
            && !path.contains("gamemode_switcher") && !path.contains("slot_highlight");
    }

    public static void recolor(NativeImage image, String path) {
        // The dark drawings that say what belongs into an empty slot: lighter than the slot
        boolean hint = path.contains("container/slot/");
        for (int y = 0; y < image.getHeight(); y++) {
            for (int x = 0; x < image.getWidth(); x++) {
                int color = image.getColorArgb(x, y);
                int r = color >> 16 & 255, g = color >> 8 & 255, b = color & 255;
                if (color >>> 24 == 0 || Math.max(r, Math.max(g, b)) - Math.min(r, Math.min(g, b)) > 10) {
                    continue;
                }
                image.setColorArgb(x, y, color & 0xFF000000 | (hint ? 0x5A4F6A : tone((r + g + b) / 3)));
            }
        }
    }

    private static int tone(int grey) {
        for (int i = 1; i < FROM.length; i++) {
            if (grey <= FROM[i]) {
                return Paint.mix(TO[i - 1], TO[i], (grey - FROM[i - 1]) / (float) (FROM[i] - FROM[i - 1])) & 0xFFFFFF;
            }
        }
        return TO[TO.length - 1];
    }
}
