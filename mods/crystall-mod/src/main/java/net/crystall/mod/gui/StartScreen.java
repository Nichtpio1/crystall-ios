package net.crystall.mod.gui;

import java.util.ArrayList;
import java.util.List;
import net.crystall.mod.Crystall;
import net.crystall.mod.Paint;
import net.crystall.mod.Touch;
import net.crystall.mod.Words;
import net.minecraft.SharedConstants;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.gui.Drawable;
import net.minecraft.client.gui.Element;
import net.minecraft.client.gui.LogoDrawer;
import net.minecraft.client.gui.screen.Screen;
import net.minecraft.client.gui.screen.TitleScreen;
import net.minecraft.client.gui.widget.ClickableWidget;
import net.minecraft.client.gui.widget.PlayerSkinWidget;
import net.minecraft.text.TranslatableTextContent;
import net.minecraft.util.Util;

/** Minecraft's start screen, arranged anew. Its own buttons stay, so buttons other mods add are there too. */
public final class StartScreen extends TitleScreen {
    private final LogoDrawer logo = new LogoDrawer(false);
    private final boolean fade;
    private long start;
    private LastPlayed last;
    private boolean looked;
    private int column;
    private int left;
    private int logoY;
    private float logoScale;
    private PlayerSkinWidget figure;
    private final java.util.Map<ClickableWidget, int[]> places = new java.util.IdentityHashMap<>();
    private boolean settled;

    public StartScreen(boolean fade) {
        super(false);
        this.fade = fade;
    }

    /** The name of a text in Minecraft's language files */
    static String key(ClickableWidget widget) {
        return widget.getMessage().getContent() instanceof TranslatableTextContent text ? text.getKey() : "";
    }

    @Override
    protected void init() {
        super.init();
        if (!looked) {
            looked = true;
            LastPlayed.find(found -> {
                last = found;
                if (client.currentScreen == this) {
                    clearAndInit();
                }
            });
        }
        boolean low = height < 260;
        column = Math.min(200, width - 40);
        left = Math.max(16, width > 480 ? width / 14 : 16) + Touch.inset(0);
        int pitch = low ? 22 : 24, gap = low ? 4 : 8;
        logoScale = low ? 0.5F : 0.7F;

        List<ClickableWidget> big = new ArrayList<>(), small = new ArrayList<>(), rest = new ArrayList<>();
        for (Element child : List.copyOf(children())) {
            if (child instanceof ClickableWidget widget) {
                switch (key(widget)) {
                    case "menu.singleplayer", "menu.multiplayer" -> big.add(widget);
                    case "menu.options", "menu.quit" -> small.add(widget);
                    case "title.credits" -> {
                        widget.setPosition(width - widget.getWidth() - 6, height - 12);
                    }
                    default -> {
                        if (widget.getWidth() <= 24) {
                            rest.add(widget);
                        } else if (widget.visible) {
                            big.add(widget);
                        }
                    }
                }
            }
        }
        int card = last == null ? 0 : (low ? 28 : 34) + gap;
        int tall = Math.round(56 * logoScale) + gap + card + big.size() * pitch + gap + 2 * pitch;
        int y = Math.max(8, (height - 14 - tall) / 2);
        logoY = y;
        y += Math.round(56 * logoScale) + gap;
        if (last != null) {
            FlatButton go = new FlatButton(left, y, column, card - gap, Words.text("continue"), () -> last.play(this));
            go.main = true;
            go.left = true;
            go.setMessage(net.minecraft.text.Text.literal(last.name));
            go.second = net.minecraft.text.Text.literal(Words.of("continue") + " · " + last.details());
            go.picture = last.picture();
            addDrawableChild(go);
            y += card;
        }
        for (ClickableWidget widget : big) {
            widget.setDimensionsAndPosition(column, 20, left, y);
            y += pitch;
        }
        y += gap;
        // Two rows of small ones: Crystall, mods or shaders; options and quit
        List<ClickableWidget> own = new ArrayList<>();
        own.add(new FlatButton(0, 0, 10, 20, Words.text("settings"), () -> client.setScreen(new SettingsScreen(this))));
        if (Crystall.mods(this) != null) {
            own.add(new FlatButton(0, 0, 10, 20, Words.text("mods"), () -> client.setScreen(Crystall.mods(this))));
        }
        if (Crystall.shaders(this) != null) {
            own.add(new FlatButton(0, 0, 10, 20, Words.text("shaders"), () -> client.setScreen(Crystall.shaders(this))));
        }
        own.forEach(this::addDrawableChild);
        row(own, y);
        row(small, y + pitch);
        int x = width - 6 - Touch.inset(2);
        for (ClickableWidget widget : rest) {
            x -= widget.getWidth();
            widget.setPosition(x, 6);
            x -= 4;
        }
        int size = Math.min(height - 70, 190);
        if (width - left - column > 150 && size > 90) {
            if (figure == null) {
                figure = new PlayerSkinWidget(size * 2 / 3, size, client.getLoadedEntityModels(), client.getSkinProvider().supplySkinTextures(client.getGameProfile(), false));
            }
            int middle = (left + column + width) / 2;
            figure.setDimensionsAndPosition(size * 2 / 3, size, middle - size / 3, (height - size) / 2);
            addDrawableChild(figure);
        } else {
            figure = null;
        }
        places.clear();
        for (Element child : children()) {
            if (child instanceof ClickableWidget widget) {
                places.put(widget, new int[] {widget.getX(), widget.getY()});
            }
        }
        settled = false;
    }

    /** Other mods change the start screen after it was built, and count on Minecraft's places for its buttons */
    private void settle() {
        settled = true;
        for (Element child : List.copyOf(children())) {
            if (child instanceof ClickableWidget widget) {
                int[] place = places.get(widget);
                if (place != null) {
                    widget.setPosition(place[0], place[1]);
                } else if (widget.getClass().getName().startsWith("com.terraformersmc.modmenu.")) {
                    remove(widget); // There is a button for the mods already
                }
            }
        }
    }

    private void row(List<ClickableWidget> widgets, int y) {
        int space = 4, wide = (column - space * (widgets.size() - 1)) / Math.max(1, widgets.size()), x = left;
        for (ClickableWidget widget : widgets) {
            widget.setDimensionsAndPosition(widget == widgets.getLast() ? left + column - x : wide, 20, x, y);
            x += wide + space;
        }
    }

    @Override
    public void render(DrawContext c, int mouseX, int mouseY, float delta) {
        if (start == 0) {
            start = Util.getMeasuringTimeMs();
        }
        if (!settled) {
            settle();
        }
        float in = fade ? Math.clamp((Util.getMeasuringTimeMs() - start) / 500F, 0, 1) : 1;
        renderPanoramaBackground(c, delta);
        int dark = left + column + 40;
        Paint.across(c, 0, 0, dark, height, 0xD8100C15, 0xB0100C15);
        Paint.across(c, dark, 0, width - dark, height, 0xB0100C15, 0x20100C15);

        c.getMatrices().pushMatrix();
        c.getMatrices().translate(left - 2 * logoScale, logoY);
        c.getMatrices().scale(logoScale, logoScale);
        // It draws around the middle of the width it is told
        logo.draw(c, 274, in, 0);
        c.getMatrices().popMatrix();

        if (figure != null) {
            String name = client.getSession().getUsername();
            int wide = textRenderer.getWidth(name) + 14, x = figure.getX() + figure.getWidth() / 2 - wide / 2, y = figure.getBottom() + 4;
            Paint.round(c, x, y, wide, 15, 5, 0xB0140F19);
            c.drawText(textRenderer, name, x + 7, y + 4, Paint.TEXT, false);
        }
        String version = "Minecraft " + SharedConstants.getGameVersion().name();
        c.drawText(textRenderer, version, 6, height - 12, Paint.fade(Paint.SOFT, in), false);
        for (Drawable child : drawables) {
            child.render(c, mouseX, mouseY, delta);
        }
    }

    @Override
    public void renderBackground(DrawContext c, int mouseX, int mouseY, float delta) {
    }

    /** Whether this screen may take the place of Minecraft's */
    public static boolean replaces(Screen screen) {
        return screen != null && screen.getClass() == TitleScreen.class;
    }
}
