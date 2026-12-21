package net.crystall.metal.gui;

import java.util.ArrayList;
import java.util.List;
import net.crystall.metal.Shaders;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gui.screen.Screen;
import net.minecraft.client.gui.screen.option.GameOptionsScreen;
import net.minecraft.client.gui.widget.ButtonWidget;
import net.minecraft.client.gui.widget.ClickableWidget;
import net.minecraft.client.gui.widget.DirectionalLayoutWidget;
import net.minecraft.screen.ScreenTexts;
import net.minecraft.text.Text;
import net.minecraft.util.Formatting;
import net.minecraft.util.Util;
import org.jspecify.annotations.Nullable;

/** Which shader pack */
public final class ShadersScreen extends GameOptionsScreen {
    public ShadersScreen(Screen parent) {
        super(parent, MinecraftClient.getInstance().options, Text.literal("Shader Packs"));
    }

    @Override
    protected void addOptions() {
        List<ClickableWidget> l = new ArrayList<>();
        l.add(this.pack(null, "Off"));
        for (String p : Shaders.packs()) {
            l.add(this.pack(p, p.replaceAll("\\.zip$", "")));
        }
        for (ClickableWidget w : l) {
            this.body.addWidgetEntry(w, null);
        }
    }

    private ClickableWidget pack(@Nullable String pack, String name) {
        boolean on = java.util.Objects.equals(pack, Shaders.selected());
        Text t = on ? Text.literal("> " + name + " <").formatted(Formatting.GREEN) : Text.literal(name);
        return ButtonWidget.builder(t, b -> {
            Shaders.select(pack);
            this.client.setScreen(new ShadersScreen(this.parent));
        }).width(310).build();
    }

    @Override
    protected void initFooter() {
        DirectionalLayoutWidget row = this.layout.addFooter(DirectionalLayoutWidget.horizontal().spacing(8));
        String pack = Shaders.selected();
        ButtonWidget settings = ButtonWidget.builder(Text.literal("Pack Settings..."), b -> this.client.setScreen(PackScreen.open(this, pack))).width(100).build();
        settings.active = pack != null;
        row.add(settings);
        row.add(ButtonWidget.builder(Text.literal("Open Folder"), b -> Util.getOperatingSystem().open(Shaders.folder())).width(100).build());
        row.add(ButtonWidget.builder(ScreenTexts.DONE, b -> this.close()).width(100).build());
    }
}
