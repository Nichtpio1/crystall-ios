package net.crystall.mod.test;

import java.util.ArrayList;
import java.util.List;
import java.util.function.Function;
import net.crystall.mod.App;
import net.crystall.mod.Config;
import net.crystall.mod.Crystall;
import net.crystall.mod.Shader;
import net.crystall.mod.Touch;
import net.crystall.mod.gui.PauseScreen;
import net.crystall.mod.gui.SettingsScreen;
import net.fabricmc.fabric.api.client.gametest.v1.context.ClientGameTestContext;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gui.Element;
import net.minecraft.client.gui.screen.Screen;
import net.minecraft.client.gui.screen.TitleScreen;
import net.minecraft.client.gui.screen.ingame.InventoryScreen;
import net.minecraft.client.gui.screen.option.VideoOptionsScreen;
import net.minecraft.client.gui.widget.ClickableWidget;
import net.minecraft.client.gui.widget.ScrollableWidget;
import net.minecraft.item.Items;

/** Inside an app that is only played here: the menus for fingers, and what the mod asks the app to do */
final class TouchTest {
    private static final List<String> asked = java.util.Collections.synchronizedList(new ArrayList<>());

    private TouchTest() {
    }

    private static String state(String device, int wide, int high, int safe) {
        return ("{'device':'" + device + "','width':" + wide + ",'height':" + high + ",'safe':[" + safe + ",0," + safe + ",21],'fps':60,'values':{'video.resolution':100,'video.full_rate':false,"
            + "'video.performance_hud':false,'control.mouse_speed':100,'control.press_duration':400,'control.slideable_hotbar':false,'control.gesture_hotbar':true,'control.gesture_mouse':true,"
            + "'control.disable_haptics':false,'control.hardware_hide':true,'control.gyroscope_enable':false,'control.gyroscope_invert_x_axis':false,'control.gyroscope_sensitivity':100,"
            + "'control.controller_look_speed':100,'control.controller_cursor_speed':100,'control.controller_invert_y':false},'ranges':{'video.resolution':[25,150],'control.mouse_speed':[25,300],"
            + "'control.press_duration':[100,1000],'control.gyroscope_sensitivity':[50,300],'control.controller_look_speed':[25,300],'control.controller_cursor_speed':[25,300]}}").replace('\'', '"');
    }

    static void app(ClientGameTestContext context, String device) {
        String state = device.equals("phone") ? state(device, 852, 393, 59) : state(device, 1180, 820, 0);
        context.runOnClient(c -> {
            App.use(request -> {
                if (request.contains("\"ask\"")) {
                    return state;
                }
                asked.add(request);
                return "{\"done\":true}";
            });
            c.onResolutionChanged();
        });
        context.waitTicks(3);
    }

    private static void language(ClientGameTestContext context, String code) {
        context.runOnClient(c -> {
            c.options.language = code;
            c.getLanguageManager().setLanguage(code);
            c.reloadResources();
        });
        context.waitTicks(5);
        context.waitFor(c -> c.getOverlay() == null, 2400);
    }

    static void noApp(ClientGameTestContext context) {
        context.runOnClient(c -> {
            App.use(null);
            c.setScreen(null);
            c.onResolutionChanged();
        });
        context.waitTicks(3);
    }

    /** In a world, with a sword in the first place of the hotbar */
    static void run(ClientGameTestContext context, java.util.function.BiConsumer<Boolean, String> check, java.util.function.Consumer<String> shot) {
        for (String device : new String[] {"pad", "phone"}) {
            app(context, device);
            check.accept(context.computeOnClient(c -> Touch.on()), "menus for fingers on the " + device);
            check.accept(asked.contains("{\"touch\":true}"), "the app was told so");
            context.setScreen(() -> new PauseScreen());
            context.waitTicks(10);
            shot.accept("touch-" + device + "-pause");
            context.setScreen(() -> new InventoryScreen(MinecraftClient.getInstance().player));
            context.waitTicks(10);
            shot.accept("touch-" + device + "-inventory");
            for (String page : context.computeOnClient(c -> SettingsScreen.pages())) {
                context.setScreen(() -> new SettingsScreen(null));
                context.runOnClient(c -> ((SettingsScreen) c.currentScreen).show(page));
                context.waitTicks(6);
                shot.accept("touch-" + device + "-settings-" + page);
            }
            context.setScreen(() -> new VideoOptionsScreen(null, MinecraftClient.getInstance(), MinecraftClient.getInstance().options));
            context.waitTicks(6);
            shot.accept("touch-" + device + "-video");
        }

        // Arabic, which runs from right to left
        language(context, "ar_sa");
        context.setScreen(() -> new PauseScreen());
        context.waitTicks(10);
        shot.accept("touch-arabic-pause");
        for (String page : context.computeOnClient(c -> SettingsScreen.pages())) {
            context.setScreen(() -> new SettingsScreen(null));
            context.runOnClient(c -> ((SettingsScreen) c.currentScreen).show(page));
            context.waitTicks(6);
            shot.accept("touch-arabic-" + page);
        }
        language(context, "en_us");
        context.setScreen(() -> new VideoOptionsScreen(null, MinecraftClient.getInstance(), MinecraftClient.getInstance().options));
        context.waitTicks(6);

        // One finger scrolls the list, and changes nothing in it
        String before = context.computeOnClient(TouchTest::choices);
        double[] list = context.computeOnClient(c -> {
            ScrollableWidget w = scrolls(c.currentScreen);
            return new double[] {w.getX() + w.getWidth() / 2.0 - 80, w.getY() + w.getHeight() * 0.8};
        });
        finger(context, list, new double[] {list[0], list[1] - 70}, 8);
        double after = context.computeOnClient(c -> scrolls(c.currentScreen).getScrollY());
        check.accept(after > 50, "the list scrolled with the finger: " + after);
        context.waitTicks(20);
        check.accept(context.computeOnClient(c -> scrolls(c.currentScreen).getScrollY()) > after, "and rolls on after it");
        check.accept(before.equals(context.computeOnClient(TouchTest::choices)), "nothing in the list was pressed");

        // The slider for the FPS limit and a switch of the app
        page(context, "speed");
        int was = context.computeOnClient(c -> c.options.getMaxFps().getValue());
        double[] fps = row(context, "FPS limit", 0.5, 0.85);
        finger(context, fps, new double[] {row(context, "FPS limit", 0.2, 0)[0], fps[1]}, 6);
        int now = context.computeOnClient(c -> c.options.getMaxFps().getValue());
        check.accept(now != was && now < 100, "the FPS limit moved from " + was + " to " + now);
        double[] rate = row(context, "Full FPS when it gets warm", 0.5, 0.5);
        finger(context, rate, rate, 1);
        check.accept(asked.contains("{\"set\":\"video.full_rate\",\"to\":true}"), "the app was asked for the full frame rate");
        double[] resolution = row(context, "Resolution", 0.5, 0.85);
        finger(context, resolution, new double[] {row(context, "Resolution", 0.3, 0)[0], resolution[1]}, 6);
        check.accept(asked.stream().filter(a -> a.contains("video.resolution")).count() == 1, "and once for the resolution: " + asked);
        page(context, "touch");
        double[] controls = row(context, "Edit the on-screen controls", 0.5, 0.5);
        finger(context, controls, controls, 1);
        check.accept(asked.contains("{\"open\":\"controls\"}"), "and for the editor of the controls");

        // Items: carry, tap, move over, look
        context.setScreen(() -> new InventoryScreen(MinecraftClient.getInstance().player));
        context.waitTicks(5);
        double[] first = slot(context, 36), other = slot(context, 27);
        check.accept(context.computeOnClient(c -> c.player.getInventory().getStack(0).isOf(Items.DIAMOND_SWORD)), "the sword is in the hotbar");
        finger(context, first, other, 6);
        check.accept(context.computeOnClient(c -> c.player.playerScreenHandler.getSlot(27).getStack().isOf(Items.DIAMOND_SWORD) && c.player.playerScreenHandler.getCursorStack().isEmpty()), "the finger carried it to another place");
        finger(context, other, other, 1);
        check.accept(context.computeOnClient(c -> c.player.playerScreenHandler.getCursorStack().isOf(Items.DIAMOND_SWORD)), "a tap takes it");
        shot.accept("touch-phone-taken");
        finger(context, first, first, 1);
        check.accept(context.computeOnClient(c -> c.player.getInventory().getStack(0).isOf(Items.DIAMOND_SWORD)), "a tap puts it back");
        double[] move = row(context, "Tap: move over", 0.5, 0.5);
        finger(context, move, move, 1);
        check.accept(context.computeOnClient(c -> Touch.tap == Touch.Tap.MOVE), "the button for moving over is on");
        finger(context, first, first, 1);
        check.accept(context.computeOnClient(c -> c.player.getInventory().getStack(0).isEmpty()), "now a tap moves it over");
        context.runOnClient(c -> Touch.tap = Touch.Tap.TAKE);
        double[] bread = slot(context, 37);
        context.getInput().setCursorPos(bread[0] * bread[2], bread[1] * bread[2]);
        context.getInput().holdMouse(0);
        context.waitTicks(14);
        shot.accept("touch-phone-look");
        context.getInput().releaseMouse(0);
        context.waitTicks(2);
        check.accept(context.computeOnClient(c -> c.player.playerScreenHandler.getCursorStack().isEmpty() && c.player.getInventory().getStack(1).isOf(Items.BREAD)), "holding only looks at the item");

        // Text
        asked.clear();
        context.setScreen(() -> new net.minecraft.client.gui.screen.ChatScreen("", false));
        context.waitTicks(4);
        check.accept(asked.contains("{\"keyboard\":true}"), "the chat brings the keyboard");
        context.setScreen(() -> null);
        context.waitTicks(4);
        check.accept(asked.contains("{\"keyboard\":false}"), "and it goes away with it");
        check.accept(context.computeOnClient(c -> c.getWindow().getScaleFactor() == c.getWindow().calculateScaleFactor(c.options.getGuiScale().getValue(), false)), "the HUD has the player's own size");
        noApp(context);
    }

    /** The Crystall shader from the settings, when somebody here can draw it */
    static void shader(ClientGameTestContext context, java.util.function.BiConsumer<Boolean, String> check, java.util.function.Consumer<String> shot) {
        if (!context.computeOnClient(c -> Shader.possible())) {
            System.out.println("[Test] nobody draws shaders here");
            return;
        }
        for (int level : new int[] {0, 2}) {
            context.runOnClient(c -> Shader.choose(level));
            context.waitTicks(80);
            check.accept(context.computeOnClient(c -> Shader.on() && Shader.level() == level), "the Crystall shader is on, " + Shader.LEVELS[level]);
            shot.accept("shader-" + Shader.LEVELS[level].toLowerCase(java.util.Locale.ROOT));
        }
        page(context, "shader");
        shot.accept("shader-settings");
        context.setScreen(() -> null);
        context.runOnClient(c -> Shader.choose(-1));
        context.waitTicks(20);
        check.accept(context.computeOnClient(c -> !Shader.on()), "and off again");
    }

    private static void page(ClientGameTestContext context, String page) {
        context.setScreen(() -> new SettingsScreen(null));
        context.runOnClient(c -> ((SettingsScreen) c.currentScreen).show(page));
        context.waitTicks(4);
    }

    /** Down at one place, up at another. Places in Minecraft's points */
    private static void finger(ClientGameTestContext context, double[] from, double[] to, int steps) {
        int scale = context.computeOnClient(c -> c.getWindow().getScaleFactor());
        context.getInput().setCursorPos(from[0] * scale, from[1] * scale);
        context.getInput().holdMouse(0);
        for (int i = 1; i <= steps && (from[0] != to[0] || from[1] != to[1]); i++) {
            context.waitTick();
            context.getInput().setCursorPos((from[0] + (to[0] - from[0]) * i / steps) * scale, (from[1] + (to[1] - from[1]) * i / steps) * scale);
        }
        // At once: after a rest a list would not roll on, and a tick is long in the test
        context.getInput().releaseMouse(0);
        context.waitTicks(2);
    }

    private static double[] slot(ClientGameTestContext context, int number) {
        return context.computeOnClient(c -> {
            var slot = c.player.playerScreenHandler.getSlot(number);
            int scale = c.getWindow().getScaleFactor();
            return new double[] {(c.getWindow().getScaledWidth() - 176) / 2 + slot.x + 8, (c.getWindow().getScaledHeight() - 166) / 2 + slot.y + 8, scale};
        });
    }

    private static double[] row(ClientGameTestContext context, String name, double x, double y) {
        double[] at = context.computeOnClient(c -> {
            for (Element e : c.currentScreen.children()) {
                if (e instanceof ClickableWidget w && w.getMessage().getString().equals(name)) {
                    return new double[] {w.getX() + w.getWidth() * x, w.getY() + w.getHeight() * y};
                }
            }
            return null;
        });
        if (at == null) {
            throw new AssertionError("There is no " + name);
        }
        return at;
    }

    private static ScrollableWidget scrolls(Screen screen) {
        return screen.children().stream().filter(e -> e instanceof ScrollableWidget).map(e -> (ScrollableWidget) e).findFirst().orElseThrow();
    }

    private static String choices(MinecraftClient c) {
        return c.options.getMaxFps().getValue() + " " + c.options.getViewDistance().getValue() + " " + c.options.getGuiScale().getValue() + " " + c.options.getEnableVsync().getValue()
            + " " + c.options.getSimulationDistance().getValue() + " " + c.options.getAo().getValue() + " " + c.options.getBobView().getValue() + " " + c.options.getCloudRenderMode().getValue();
    }
}
