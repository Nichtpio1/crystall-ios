package net.crystall.mod.hud;

import java.util.ArrayList;
import java.util.List;
import net.crystall.mod.Paint;
import net.crystall.mod.Words;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gl.RenderPipelines;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.gui.hud.InGameHud;
import net.minecraft.client.network.PlayerListEntry;
import net.minecraft.client.option.GameOptions;
import net.minecraft.client.option.KeyBinding;
import net.minecraft.client.resource.language.I18n;
import net.minecraft.entity.EquipmentSlot;
import net.minecraft.entity.effect.StatusEffectInstance;
import net.minecraft.item.ItemStack;

/** The parts Crystall can show while one plays */
public final class Hud {
    public static final List<Part> PARTS = List.of(
        new Part.Lines("fps", true, 0, 0) {
            @Override
            List<String> lines(MinecraftClient client) {
                return List.of(client.getCurrentFps() + " FPS");
            }
        },
        new Part.Lines("place", true, 0, 0.07F) {
            @Override
            List<String> lines(MinecraftClient client) {
                if (client.player == null) {
                    return List.of("0, 64, 0");
                }
                String biome = client.world.getBiome(client.player.getBlockPos()).getKey().map(k -> I18n.translate(k.getValue().toTranslationKey("biome"))).orElse("");
                return List.of(place(client), biome);
            }
        },
        new Part.Lines("time", false, 0, 0.19F) {
            @Override
            List<String> lines(MinecraftClient client) {
                return List.of(day(client));
            }
        },
        new Part.Lines("ping", false, 0, 0.26F) {
            @Override
            List<String> lines(MinecraftClient client) {
                PlayerListEntry own = client.player == null ? null : client.player.networkHandler.getPlayerListEntry(client.player.getUuid());
                return List.of((own == null ? 0 : own.getLatency()) + " ms");
            }
        },
        new Armor(), new Effects(), new Keys()
    );

    private Hud() {
    }

    public static void draw(DrawContext c, MinecraftClient client) {
        if (client.player == null || client.options.hudHidden || client.getDebugHud().shouldShowDebugHud() || client.currentScreen instanceof net.crystall.mod.gui.HudScreen
            || client.currentScreen instanceof net.crystall.mod.gui.PauseScreen) {
            return;
        }
        int w = c.getScaledWindowWidth(), h = c.getScaledWindowHeight();
        for (Part part : PARTS) {
            if (part.on.on()) {
                part.draw(c, client, part.x(w), part.y(h), 1);
            }
        }
    }

    public static boolean effects() {
        return PARTS.get(5).on.on();
    }

    public static String place(MinecraftClient client) {
        if (client.player == null) {
            return "";
        }
        var at = client.player.getBlockPos();
        String side = switch (client.player.getHorizontalFacing()) {
            case NORTH -> "N";
            case SOUTH -> "S";
            case WEST -> "W";
            default -> client.options.language.startsWith("de") ? "O" : "E";
        };
        return at.getX() + ", " + at.getY() + ", " + at.getZ() + " " + side;
    }

    public static String day(MinecraftClient client) {
        long time = client.world == null ? 6000 : client.world.getTimeOfDay();
        long minutes = (time % 24000 * 60 / 1000 + 360) % 1440;
        return Words.of("day", time / 24000 + 1) + String.format(", %02d:%02d", minutes / 60, minutes % 60);
    }

    private static final class Armor extends Part {
        private static final EquipmentSlot[] SLOTS = {EquipmentSlot.HEAD, EquipmentSlot.CHEST, EquipmentSlot.LEGS, EquipmentSlot.FEET, EquipmentSlot.MAINHAND};

        Armor() {
            super("armor", true, 1, 0.6F);
        }

        private static List<ItemStack> items(MinecraftClient client) {
            List<ItemStack> all = new ArrayList<>();
            if (client.player != null) {
                for (EquipmentSlot slot : SLOTS) {
                    ItemStack item = client.player.getEquippedStack(slot);
                    if (item.isDamageable()) {
                        all.add(item);
                    }
                }
            }
            return all;
        }

        @Override
        public int wide(MinecraftClient client) {
            return 50;
        }

        @Override
        public int tall(MinecraftClient client) {
            return Math.max(1, items(client).size()) * 18 + 4;
        }

        @Override
        public void draw(DrawContext c, MinecraftClient client, int x, int y, float clear) {
            List<ItemStack> items = items(client);
            if (items.isEmpty()) {
                if (client.currentScreen instanceof net.crystall.mod.gui.HudScreen) {
                    plate(c, x, y, 50, 22, clear);
                    c.drawText(client.textRenderer, "100 %", x + 14, y + 7, Paint.fade(Paint.SOFT, clear), false);
                }
                return;
            }
            plate(c, x, y, 50, tall(client), clear);
            for (int i = 0; i < items.size(); i++) {
                ItemStack item = items.get(i);
                int left = 100 - Math.round(item.getDamage() * 100F / item.getMaxDamage());
                c.drawItemWithoutEntity(item, x + 3, y + 3 + i * 18);
                c.drawText(client.textRenderer, left + "%", x + 22, y + 8 + i * 18, Paint.fade(left > 25 ? Paint.TEXT : left > 10 ? 0xFFFFB84D : 0xFFFF7D76, clear), false);
            }
        }
    }

    private static final class Effects extends Part {
        Effects() {
            super("effects", true, 1, 0);
        }

        private static List<StatusEffectInstance> all(MinecraftClient client) {
            return client.player == null ? List.of() : client.player.getStatusEffects().stream().filter(StatusEffectInstance::shouldShowIcon).sorted().toList().reversed();
        }

        private static String name(StatusEffectInstance effect) {
            String name = I18n.translate(effect.getTranslationKey());
            return effect.getAmplifier() > 0 ? name + " " + I18n.translate("potion.potency." + effect.getAmplifier()) : name;
        }

        private static String time(StatusEffectInstance effect) {
            if (effect.isInfinite()) {
                return "∞";
            }
            int seconds = effect.getDuration() / 20;
            return seconds / 60 + String.format(":%02d", seconds % 60);
        }

        @Override
        public int wide(MinecraftClient client) {
            return all(client).stream().mapToInt(e -> client.textRenderer.getWidth(name(e))).max().orElse(40) + 32;
        }

        @Override
        public int tall(MinecraftClient client) {
            return Math.max(1, all(client).size()) * 24;
        }

        @Override
        public void draw(DrawContext c, MinecraftClient client, int x, int y, float clear) {
            List<StatusEffectInstance> all = all(client);
            int w = wide(client);
            if (all.isEmpty() && client.currentScreen instanceof net.crystall.mod.gui.HudScreen) {
                plate(c, x, y, w, 22, clear);
                c.drawText(client.textRenderer, Words.of("hud.effects"), x + 8, y + 7, Paint.fade(Paint.SOFT, clear), false);
            }
            for (StatusEffectInstance effect : all) {
                plate(c, x, y, w, 22, clear);
                c.drawGuiTexture(RenderPipelines.GUI_TEXTURED, InGameHud.getEffectTexture(effect.getEffectType()), x + 3, y + 2, 18, 18);
                c.drawText(client.textRenderer, name(effect), x + 25, y + 3, Paint.TEXT, false);
                c.drawText(client.textRenderer, time(effect), x + 25, y + 12, effect.isInfinite() || effect.getDuration() > 200 ? Paint.SOFT : 0xFFFFB84D, false);
                y += 24;
            }
        }
    }

    private static final class Keys extends Part {
        Keys() {
            super("keys", false, 1, 0.3F);
        }

        @Override
        public int wide(MinecraftClient client) {
            return 62;
        }

        @Override
        public int tall(MinecraftClient client) {
            return 74;
        }

        private static void key(DrawContext c, MinecraftClient client, KeyBinding key, String name, int x, int y, int w, int h, float clear) {
            boolean down = key.isPressed();
            Paint.round(c, x, y, w, h, 4, Paint.fade(down ? 0xE08B46C8 : 0xA0140F19, clear));
            if (name == null) {
                Paint.round(c, x + w / 2F - 8, y + h / 2F - 1, 16, 2, 1, Paint.fade(Paint.TEXT, clear));
            } else {
                c.drawText(client.textRenderer, name, x + (w - client.textRenderer.getWidth(name)) / 2 + 1, y + (h - 8) / 2, Paint.fade(Paint.TEXT, clear), false);
            }
        }

        private static String name(KeyBinding key) {
            String name = key.getBoundKeyLocalizedText().getString();
            return name.length() > 2 ? name.substring(0, 2) : name;
        }

        @Override
        public void draw(DrawContext c, MinecraftClient client, int x, int y, float clear) {
            GameOptions o = client.options;
            key(c, client, o.forwardKey, name(o.forwardKey), x + 21, y, 20, 18, clear);
            key(c, client, o.leftKey, name(o.leftKey), x, y + 19, 20, 18, clear);
            key(c, client, o.backKey, name(o.backKey), x + 21, y + 19, 20, 18, clear);
            key(c, client, o.rightKey, name(o.rightKey), x + 42, y + 19, 20, 18, clear);
            key(c, client, o.attackKey, "L", x, y + 38, 30, 18, clear);
            key(c, client, o.useKey, "R", x + 32, y + 38, 30, 18, clear);
            key(c, client, o.jumpKey, null, x, y + 57, 62, 14, clear);
        }
    }
}
