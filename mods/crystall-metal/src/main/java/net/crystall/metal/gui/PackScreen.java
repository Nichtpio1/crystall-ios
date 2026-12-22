package net.crystall.metal.gui;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import net.crystall.metal.CM;
import net.crystall.metal.Shaders;
import net.crystall.metal.shaders.ShaderPack;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gui.screen.Screen;
import net.minecraft.client.gui.screen.option.GameOptionsScreen;
import net.minecraft.client.gui.tooltip.Tooltip;
import net.minecraft.client.gui.widget.ButtonWidget;
import net.minecraft.client.gui.widget.ClickableWidget;
import net.minecraft.client.gui.widget.CyclingButtonWidget;
import net.minecraft.client.gui.widget.DirectionalLayoutWidget;
import net.minecraft.screen.ScreenTexts;
import net.minecraft.text.Text;

/** The settings of a shader pack, in the order its author gave them */
public final class PackScreen extends GameOptionsScreen {
    /** The pack and what was changed, for all pages */
    private static final class State {
        final String file;
        final ShaderPack pack;
        final Map<String, String> values;
        final Map<String, Map<String, String>> profiles = new LinkedHashMap<>();
        boolean dirty;

        State(String file) throws java.io.IOException {
            this.file = file;
            this.values = Shaders.options(file);
            try (ShaderPack p = new ShaderPack(Shaders.folder().resolve(file), this.values)) {
                this.pack = p;
            }
            for (String k : this.pack.properties.keySet()) {
                if (k.startsWith("profile.")) {
                    Map<String, String> m = new HashMap<>();
                    this.profile(k, m, 0);
                    this.profiles.put(k.substring(8), m);
                }
            }
        }

        private void profile(String key, Map<String, String> into, int depth) {
            for (String t : this.pack.properties.getOrDefault(key, "").split("\\s+")) {
                int e = Math.max(t.indexOf('='), t.indexOf(':'));
                if (t.startsWith("profile.") && depth < 8) {
                    this.profile(t, into, depth + 1);
                } else if (e > 0) {
                    into.put(t.substring(0, e), t.substring(e + 1));
                } else if (t.startsWith("!")) {
                    into.put(t.substring(1), "false");
                } else if (!t.isEmpty()) {
                    into.put(t, "true");
                }
            }
            into.keySet().removeIf(k -> !this.pack.options.containsKey(k));
        }

        String get(ShaderPack.Option o) {
            return this.values.getOrDefault(o.name(), o.standard());
        }

        void set(ShaderPack.Option o, String v) {
            if (v.equals(o.standard())) {
                this.values.remove(o.name());
            } else {
                this.values.put(o.name(), v);
            }
            this.dirty = true;
        }

        String profile() {
            for (Map.Entry<String, Map<String, String>> p : this.profiles.entrySet()) {
                if (p.getValue().entrySet().stream().allMatch(e -> e.getValue().equals(this.get(this.pack.options.get(e.getKey()))))) {
                    return p.getKey();
                }
            }
            return "Custom";
        }

        String text(String key, String standard) {
            return this.pack.language.getOrDefault(key, standard);
        }
    }

    private final State state;
    private final String page;

    private PackScreen(Screen parent, State state, String page) {
        super(parent, MinecraftClient.getInstance().options, Text.literal(page.isEmpty() ? state.file.replaceAll("\\.zip$", "") : state.text("screen." + page, page)));
        this.state = state;
        this.page = page;
    }

    public static Screen open(Screen parent, String file) {
        try {
            return new PackScreen(parent, new State(file), "");
        } catch (Exception e) {
            CM.LOGGER.error("Can't read the settings of {}", file, e);
            return parent;
        }
    }

    @Override
    protected void addOptions() {
        Map<String, String> p = this.state.pack.properties;
        String layout = p.get(this.page.isEmpty() ? "screen" : "screen." + this.page);
        List<ClickableWidget> l = new ArrayList<>();
        Set<String> todo = new LinkedHashSet<>(this.state.pack.options.keySet());
        if (layout == null) {
            layout = (this.state.profiles.isEmpty() ? "" : "<profile> ") + "*";
        }
        p.forEach((k, v) -> {
            if (k.equals("screen") || k.startsWith("screen.")) {
                todo.removeAll(List.of(v.split("\\s+")));
            }
        });
        for (String t : layout.strip().split("\\s+")) {
            if (t.equals("*")) {
                todo.forEach(n -> l.add(this.option(this.state.pack.options.get(n))));
            } else if (t.equals("<profile>")) {
                if (!this.state.profiles.isEmpty()) {
                    l.add(this.profile());
                }
            } else if (t.startsWith("[") && t.endsWith("]")) {
                String n = t.substring(1, t.length() - 1);
                l.add(ButtonWidget.builder(Text.literal(this.state.text("screen." + n, n) + "..."), b -> this.client.setScreen(new PackScreen(this, this.state, n))).build());
            } else if (this.state.pack.options.containsKey(t)) {
                l.add(this.option(this.state.pack.options.get(t)));
            }
        }
        this.body.addAll(l);
    }

    private ClickableWidget profile() {
        List<String> names = new ArrayList<>(this.state.profiles.keySet());
        String now = this.state.profile();
        if (!names.contains(now)) {
            names.add(now);
        }
        return CyclingButtonWidget.<String>builder(v -> Text.literal(this.state.text("profile." + v, v)), now).values(names)
            .build(0, 0, 150, 20, Text.literal(this.state.text("option.profile", "Profile")), (b, v) -> {
                Map<String, String> m = this.state.profiles.get(v);
                if (m != null) {
                    m.forEach((k, x) -> this.state.set(this.state.pack.options.get(k), x));
                }
            });
    }

    private ClickableWidget option(ShaderPack.Option o) {
        List<String> values = new ArrayList<>(o.values());
        String now = this.state.get(o);
        if (!values.contains(now)) {
            values.add(0, now);
        }
        String prefix = this.state.text("prefix." + o.name(), "");
        String suffix = this.state.text("suffix." + o.name(), "");
        CyclingButtonWidget<String> b = CyclingButtonWidget.<String>builder(v -> o.toggle()
            ? v.equals("true") ? ScreenTexts.ON : ScreenTexts.OFF
            : Text.literal(prefix + this.state.text("value." + o.name() + "." + v, v) + suffix), now).values(values)
            .build(0, 0, 150, 20, Text.literal(this.state.text("option." + o.name(), o.name())), (x, v) -> this.state.set(o, v));
        String comment = this.state.text("option." + o.name() + ".comment", "");
        if (!comment.isEmpty()) {
            b.setTooltip(Tooltip.of(Text.literal(comment)));
        }
        return b;
    }

    @Override
    protected void initFooter() {
        DirectionalLayoutWidget row = this.layout.addFooter(DirectionalLayoutWidget.horizontal().spacing(8));
        if (this.page.isEmpty()) {
            row.add(ButtonWidget.builder(Text.literal("Reset"), b -> {
                this.state.values.clear();
                this.state.dirty = true;
                this.client.setScreen(new PackScreen(this.parent, this.state, ""));
            }).width(150).build());
        }
        row.add(ButtonWidget.builder(ScreenTexts.DONE, b -> this.close()).width(150).build());
    }

    @Override
    public void close() {
        if (this.page.isEmpty()) {
            if (this.state.dirty) {
                Shaders.setOptions(this.state.file, this.state.values);
            }
            super.close();
        } else {
            // A fresh page: a setting here can change the profile there
            this.client.setScreen(this.parent instanceof PackScreen p ? new PackScreen(p.parent, this.state, p.page) : this.parent);
        }
    }
}
