package net.crystall.mod.gui;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import net.crystall.mod.App;
import net.crystall.mod.Config;
import net.crystall.mod.Crystall;
import net.crystall.mod.Paint;
import net.crystall.mod.Shader;
import net.crystall.mod.Speed;
import net.crystall.mod.Touch;
import net.crystall.mod.Words;
import net.minecraft.client.gui.Click;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.gui.screen.Screen;
import net.minecraft.client.gui.screen.option.ControlsOptionsScreen;
import net.minecraft.client.option.GameOptions;
import net.minecraft.client.option.KeyBinding;
import net.minecraft.client.option.SimpleOption;
import net.minecraft.text.Text;

/** Everything Crystall does. Inside the app also the app's own settings, which change at once. */
public final class SettingsScreen extends Screen implements Touch.Scrolls {
    private static String page = "look";
    private final Screen parent;
    private final List<Rows.Row> rows = new ArrayList<>();
    private double scroll;
    private boolean containers;

    public SettingsScreen(Screen parent) {
        super(Words.text("settings"));
        this.parent = parent;
        containers = Config.CONTAINERS.on();
    }

    /** Which pages there are here */
    public static List<String> pages() {
        List<String> all = new ArrayList<>(List.of("look", "play", "speed"));
        if (App.there()) {
            all.add("touch");
        }
        all.addAll(List.of("shader", "hud", "keys"));
        return all;
    }

    public void show(String to) {
        page = to;
        scroll = 0;
        clearAndInit();
    }

    // The panel: the whole screen of a phone, a sheet in the middle on everything larger

    private int left() {
        return Math.max((width - 480) / 2, Touch.inset(0) + (small() ? 4 : 12));
    }

    private int right() {
        return Math.min((width + 480) / 2, width - Touch.inset(2) - (small() ? 4 : 12));
    }

    private boolean small() {
        return height < 250;
    }

    private int top() {
        return small() ? 4 : 10;
    }

    private int side() {
        return Math.clamp((right() - left()) / 4, 78, 112);
    }

    private int listTop() {
        return top() + 30;
    }

    private int listBottom() {
        return height - top() - 8;
    }

    @Override
    protected void init() {
        List<String> pages = pages();
        if (!pages.contains(page)) {
            page = pages.getFirst();
        }
        int x = left() + 8, y = listTop(), pitch = Math.min(26, (listBottom() - listTop() + 4) / pages.size());
        for (String each : pages) {
            FlatButton button = addDrawableChild(new FlatButton(x, y, side() - 12, pitch - 4, Words.text(each), () -> show(each)));
            button.left = true;
            button.main = page.equals(each);
            y += pitch;
        }
        addDrawableChild(new FlatButton(right() - 66, top() + 6, 58, 19, Words.text("done"), this::close));

        rows.clear();
        switch (page) {
            case "look" -> {
                Config.LOOK.forEach(this::add);
                rows.add(slide("hudsize", client.options.getGuiScale(), 0, client.getWindow().calculateScaleFactor(0, false), 1, true, v -> v == 0 ? Words.of("auto") : "" + v));
            }
            case "play" -> Config.PLAY.forEach(this::add);
            case "speed" -> speed();
            case "touch" -> touch();
            case "shader" -> shader();
            case "hud" -> {
                rows.add(new Rows.Go("hud.edit", () -> client.setScreen(new HudScreen(this))));
                net.crystall.mod.hud.Hud.PARTS.forEach(part -> add(part.on));
            }
            default -> rows.add(new Rows.Go("keys.edit", () -> client.setScreen(new ControlsOptionsScreen(this, client.options))));
        }
        int at = left() + side() + 2, wide = right() - 8 - at;
        for (Rows.Row row : rows) {
            row.setX(at);
            row.setWidth(wide);
            row.top = listTop();
            row.bottom = listBottom();
            addDrawableChild(row);
        }
        place();
    }

    private void add(Config.Switch s) {
        rows.add(new Rows.Toggle(s.id, s::on, to -> s.flip()));
    }

    /** One of Minecraft's own options */
    private Rows.Slide slide(String id, SimpleOption<Integer> option, int least, int most, int step, boolean late, java.util.function.IntFunction<String> say) {
        return new Rows.Slide(id, least, most, step, late, option::getValue, to -> {
            option.setValue(to);
            client.options.write();
        }, say);
    }

    private void app(String id, String key) {
        if (App.has(key)) {
            rows.add(new Rows.Toggle(id, () -> App.on(key), to -> App.set(key, to)));
        }
    }

    private void app(String id, String key, int step, boolean late, String unit) {
        if (App.has(key)) {
            int[] range = App.range(key);
            rows.add(new Rows.Slide(id, range[0], range[1], step, late, () -> App.number(key), to -> App.set(key, to), v -> v + unit));
        }
    }

    private void speed() {
        GameOptions o = client.options;
        rows.add(slide("fps", o.getMaxFps(), 10, 260, 10, false, v -> v >= 260 ? Words.of("fps.all") : "" + v));
        app("free_fps", "video.free_fps");
        app("full_rate", "video.full_rate");
        app("resolution", "video.resolution", 5, true, " %");
        if (Speed.possible()) {
            int[] sizes = {100, 0, 85, 75, 67, 50};
            rows.add(new Rows.Toggle("fast.world", Speed::world, Speed::world));
            rows.add(new Rows.Pick("fast.scale", Arrays.stream(sizes).mapToObj(s -> s == 100 ? Words.of("off") : s == 0 ? Words.of("auto") : s + " %").toArray(String[]::new),
                () -> Math.max(0, Arrays.stream(sizes).boxed().toList().indexOf(Speed.scale())), to -> Speed.scale(sizes[to])));
        }
        rows.add(slide("distance", o.getViewDistance(), 2, 32, 1, true, v -> Words.of("chunks", v)));
        rows.add(slide("simulation", o.getSimulationDistance(), 5, 32, 1, true, v -> Words.of("chunks", v)));
        rows.add(new Rows.Toggle("vsync", o.getEnableVsync()::getValue, to -> {
            o.getEnableVsync().setValue(to);
            o.write();
        }));
        app("performance_hud", "video.performance_hud");
    }

    private void touch() {
        String[] kinds = {"auto", "pad", "phone", "off"};
        rows.add(new Rows.Pick("menus.touch", Arrays.stream(kinds).map(k -> Words.of(k.equals("auto") || k.equals("off") ? k : "kind." + k)).toArray(String[]::new),
            () -> Math.max(0, Arrays.asList(kinds).indexOf(Config.get("touch", "auto"))), to -> {
                Config.set("touch", kinds[to]);
                client.onResolutionChanged(); // builds this menu anew, in its new size
            }));
        rows.add(new Rows.Go("app.controls", () -> App.open("controls")));
        rows.add(new Rows.Go("app.settings", () -> App.open("settings")));
        rows.add(new Rows.Go("app.clips", () -> App.open("clips")));
        app("mouse_speed", "control.mouse_speed", 5, false, " %");
        app("press_duration", "control.press_duration", 50, true, " ms");
        app("gesture_mouse", "control.gesture_mouse");
        app("gesture_hotbar", "control.gesture_hotbar");
        app("slideable_hotbar", "control.slideable_hotbar");
        app("disable_haptics", "control.disable_haptics");
        app("gyroscope_enable", "control.gyroscope_enable");
        app("gyroscope_sensitivity", "control.gyroscope_sensitivity", 5, true, " %");
        app("gyroscope_invert", "control.gyroscope_invert_x_axis");
        app("hardware_hide", "control.hardware_hide");
        app("controller_look", "control.controller_look_speed", 5, false, " %");
        app("controller_cursor", "control.controller_cursor_speed", 5, false, " %");
        app("controller_invert", "control.controller_invert_y");
    }

    private void shader() {
        if (!Shader.possible()) {
            return;
        }
        String[] levels = {Words.of("off"), Words.of("level.fast"), Words.of("level.normal"), Words.of("level.beautiful")};
        rows.add(new Rows.Pick("shader.level", levels, () -> Shader.on() ? Shader.level() + 1 : 0, to -> {
            Shader.choose(to - 1);
            clearAndInit();
        }));
        if (Shader.on()) {
            option("WATER_WAVES", "1.0", "0.0", "0.5", "0.75", "1.0", "1.25", "1.5", "2.0");
            option("WATER_CLEAR", "1.0", "0.4", "0.7", "1.0", "1.5", "2.5");
            option("WATER_CAUSTICS");
            option("SHADOWS");
            option("GODRAYS");
            option("CLOUDS", "2", "0", "1", "2");
            option("BLOOM");
            option("WAVING_PLANTS");
            option("WAVING_LEAVES");
            option("BRIGHTNESS", "1.0", "0.6", "0.7", "0.8", "0.9", "1.0", "1.1", "1.2", "1.35", "1.5");
            option("SATURATION", "1.05", "0.0", "0.5", "0.8", "0.9", "1.0", "1.05", "1.1", "1.2", "1.35");
            option("FOG", "1.0", "0.0", "0.5", "1.0", "1.5", "2.0");
        }
        rows.add(new Rows.Go("shader.others", () -> client.setScreen(Crystall.shaders(this))));
    }

    private void option(String name) {
        rows.add(new Rows.Toggle("shader." + name, () -> Shader.get(name, "true").equals("true"), to -> Shader.set(name, "" + to)));
    }

    private void option(String name, String usual, String... values) {
        List<String> all = List.of(values);
        rows.add(new Rows.Slide("shader." + name, 0, values.length - 1, 1, true, () -> {
            int at = all.indexOf(Shader.get(name, usual));
            return at < 0 ? all.indexOf(usual) : at;
        }, to -> Shader.set(name, values[to]), at -> name.equals("CLOUDS") ? Words.of(new String[] {"off", "clouds.flat", "clouds.deep"}[at]) : Math.round(Float.parseFloat(values[at]) * 100) + " %"));
    }

    private void place() {
        int all = rows.stream().mapToInt(Rows.Row::getHeight).sum() + 4 * Math.max(0, rows.size() - 1), room = listBottom() - listTop();
        scroll = Math.clamp(scroll, 0, Math.max(0, all - room));
        int y = listTop() - (int) Math.round(scroll);
        for (Rows.Row row : rows) {
            row.setY(y);
            // Half a row at the edge is drawn cut off, but cannot be hit outside of the list
            row.visible = y + row.getHeight() > listTop() && y < listBottom();
            y += row.getHeight() + 4;
        }
    }

    @Override
    public boolean scrollsAt(double x, double y) {
        return x >= left() + side() && x < right() && y >= listTop() && y < listBottom();
    }

    @Override
    public void scrollBy(double pixels) {
        scroll += pixels;
        place();
    }

    @Override
    public boolean mouseScrolled(double x, double y, double sideways, double up) {
        scrollBy(-up * 20);
        return true;
    }

    @Override
    public void renderBackground(DrawContext c, int mouseX, int mouseY, float delta) {
        super.renderBackground(c, mouseX, mouseY, delta);
        int x = left(), wide = right() - x;
        Paint.round(c, x, top(), wide, height - 2 * top(), 9, 0xF217131C);
        Paint.ring(c, x, top(), wide, height - 2 * top(), 9, 0.5F, Paint.EDGE);
        c.drawText(textRenderer, "Crystall", x + 14, top() + 12, Paint.TEXT, false);
        int at = x + side() + 8;
        c.drawText(textRenderer, Words.of(page), at, top() + 12, Paint.SOFT, false);
        // Minecraft measures Arabic before it joins the letters, which then need more room
        int text = (right() - 16 - at) * (client.options.language.startsWith("ar") ? 3 : 4) / 4;
        if (page.equals("keys")) {
            int y = listTop() + 34;
            for (KeyBinding key : Crystall.ALL) {
                c.drawText(textRenderer, Text.translatable(key.getId()), at, y, Paint.TEXT, false);
                Text name = key.isUnbound() ? Words.text("key.none") : key.getBoundKeyLocalizedText();
                c.drawText(textRenderer, name, right() - 14 - textRenderer.getWidth(name), y, key.isUnbound() ? Paint.FAINT : Paint.ACCENT_LIGHT, false);
                y += 18;
            }
            c.drawWrappedText(textRenderer, Words.text("keys.hint"), at, y + 4, text, Paint.FAINT, false);
        } else if (page.equals("shader") && rows.isEmpty()) {
            c.drawWrappedText(textRenderer, Words.text(App.there() ? "shader.none.app" : "shader.none"), at, listTop() + 6, text, Paint.SOFT, false);
        }
    }

    @Override
    public void close() {
        client.setScreen(parent);
        if (containers != Config.CONTAINERS.on()) {
            client.reloadResources();  // they are recoloured while they load
        }
    }
}
