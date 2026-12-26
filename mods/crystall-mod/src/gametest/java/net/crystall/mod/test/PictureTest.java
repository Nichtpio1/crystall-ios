package net.crystall.mod.test;

import net.crystall.mod.Config;
import net.crystall.mod.Crystall;
import net.crystall.mod.gui.HudScreen;
import net.crystall.mod.gui.PauseScreen;
import net.crystall.mod.gui.SettingsScreen;
import net.crystall.mod.gui.StartScreen;
import net.fabricmc.fabric.api.client.gametest.v1.FabricClientGameTest;
import net.fabricmc.fabric.api.client.gametest.v1.context.ClientGameTestContext;
import net.fabricmc.fabric.api.client.gametest.v1.context.TestSingleplayerContext;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gui.screen.GameMenuScreen;
import net.minecraft.client.gui.screen.Screen;
import net.minecraft.client.gui.screen.TitleScreen;
import net.minecraft.client.gui.screen.ingame.InventoryScreen;
import net.minecraft.client.gui.screen.multiplayer.MultiplayerScreen;
import net.minecraft.client.gui.screen.option.OptionsScreen;
import net.minecraft.client.gui.screen.option.VideoOptionsScreen;
import net.minecraft.client.gui.screen.world.CreateWorldScreen;
import net.minecraft.client.gui.screen.world.SelectWorldScreen;
import net.minecraft.client.gui.widget.ClickableWidget;
import net.minecraft.client.option.KeyBinding;
import net.minecraft.world.GameMode;

/** Opens every menu the mod touches, at several sizes, and takes a picture of each. */
public class PictureTest implements FabricClientGameTest {
    private static void check(boolean right, String what) {
        System.out.println("[Test] " + (right ? "ok " : "WRONG ") + what);
        if (!right) {
            wrong++;
        }
    }

    private static int wrong;

    @Override
    public void runTest(ClientGameTestContext context) {
        context.waitForScreen(TitleScreen.class);
        context.runOnClient(c -> c.options.getViewDistance().setValue(5));
        check(context.computeOnClient(c -> c.currentScreen instanceof StartScreen), "the start screen is ours");
        check(context.computeOnClient(c -> KeyBinding.byId("crystall.key.zoom") != null && java.util.Arrays.asList(c.options.allKeys).contains(Crystall.ZOOM)), "the keys are in the options");
        context.waitTicks(30);
        sizes(context, "start-empty");
        for (int scale : new int[] {3}) {
            scale(context, scale);
            open(context, "options", () -> new OptionsScreen(new TitleScreen(), MinecraftClient.getInstance().options));
            open(context, "video", () -> new VideoOptionsScreen(new TitleScreen(), MinecraftClient.getInstance(), MinecraftClient.getInstance().options));
            open(context, "servers", () -> new MultiplayerScreen(new TitleScreen()));
        }
        context.runOnClient(c -> CreateWorldScreen.show(c, () -> c.setScreen(null)));
        context.waitTicks(20);
        shot(context, "new-world");
        context.setScreen(() -> new TitleScreen());
        context.waitTicks(5);

        try (TestSingleplayerContext world = context.worldBuilder().create()) {
            run(world, "time set 2000", "weather clear", "gamemode survival @p", "give @p diamond_sword[damage=300]", "give @p bread 12", "give @p oak_log 40",
                "give @p blue_shulker_box[container=[{slot:0,item:{id:\"diamond\",count:12}},{slot:4,item:{id:\"golden_apple\",count:3}},{slot:11,item:{id:\"elytra\",count:1}}]]",
                "item replace entity @p armor.head with iron_helmet[damage=120]", "item replace entity @p armor.chest with diamond_chestplate",
                "item replace entity @p armor.legs with iron_leggings[damage=205]", "item replace entity @p armor.feet with golden_boots",
                "item replace entity @p weapon.offhand with shield", "xp set @p 12 levels", "xp add @p 14 points",
                "effect give @p speed 90 1", "effect give @p night_vision infinite 0", "effect give @p strength 8 0");
            world.getClientWorld().waitForChunksRender();
            context.waitTicks(40);
            sizes(context, "game");
            context.runOnClient(c -> Crystall.ZOOM.setPressed(true));
            context.waitTicks(20);
            shot(context, "zoom");
            context.runOnClient(c -> Crystall.ZOOM.setPressed(false));

            context.runOnClient(c -> c.openGameMenu(false));
            context.waitTicks(10);
            check(context.computeOnClient(c -> c.currentScreen instanceof PauseScreen), "the pause menu is ours");
            sizes(context, "pause");
            check(context.computeOnClient(c -> fits(c.currentScreen)), "all buttons of the pause menu are on the screen");
            open(context, "settings", () -> new SettingsScreen(new GameMenuScreen(true)));
            context.runOnClient(c -> press(c.currentScreen, 1));
            context.waitTicks(4);
            sizes(context, "settings-play");
            context.runOnClient(c -> press(c.currentScreen, 2));
            context.waitTicks(4);
            shot(context, "settings-hud");
            context.runOnClient(c -> press(c.currentScreen, 3));
            context.waitTicks(4);
            shot(context, "settings-keys");
            context.runOnClient(c -> net.crystall.mod.hud.Hud.PARTS.forEach(p -> p.on(true)));
            open(context, "hud", () -> new HudScreen(null));
            context.setScreen(() -> null);
            open(context, "inventory", () -> new InventoryScreen(MinecraftClient.getInstance().player));
            context.setScreen(() -> null);
            for (String block : new String[] {"chest", "furnace", "crafting_table", "anvil", "enchanting_table", "brewing_stand", "stonecutter", "loom", "smithing_table", "grindstone"}) {
                run(world, "execute at @p run setblock ~2 ~ ~ " + block);
                world.getServer().runOnServer(server -> {
                    var player = server.getPlayerManager().getPlayerList().getFirst();
                    var at = player.getBlockPos().east(2);
                    var state = player.getEntityWorld().getBlockState(at);
                    player.openHandledScreen(state.createScreenHandlerFactory(player.getEntityWorld(), at));
                });
                context.waitTicks(10);
                shot(context, "box-" + block);
                context.runOnClient(c -> {
                    if (c.player != null) {
                        c.player.closeHandledScreen();
                    }
                });
                context.waitTicks(4);
            }
            run(world, "gamemode creative @p");
            context.waitTicks(5);
            open(context, "creative", () -> new net.minecraft.client.gui.screen.ingame.CreativeInventoryScreen(MinecraftClient.getInstance().player, MinecraftClient.getInstance().player.networkHandler.getEnabledFeatures(), true));
            context.setScreen(() -> null);
            open(context, "advancements", () -> new net.minecraft.client.gui.screen.advancement.AdvancementsScreen(MinecraftClient.getInstance().player.networkHandler.getAdvancementHandler(), null));
            context.setScreen(() -> null);
            open(context, "statistics", () -> new net.minecraft.client.gui.screen.StatsScreen(null, MinecraftClient.getInstance().player.getStatHandler()));
            context.setScreen(() -> null);
            open(context, "chat", () -> new net.minecraft.client.gui.screen.ChatScreen("/time ", false));
            context.setScreen(() -> null);
            run(world, "gamemode survival @p");
            context.waitTicks(5);
            // The tooltip of the shulker box
            context.setScreen(() -> new InventoryScreen(MinecraftClient.getInstance().player));
            context.waitTicks(5);
            int[] at = context.computeOnClient(c -> new int[] {(c.getWindow().getScaledWidth() - 176) / 2 + 8 + 3 * 18 + 8, (c.getWindow().getScaledHeight() - 166) / 2 + 142 + 8, c.getWindow().getScaleFactor()});
            context.getInput().setCursorPos(at[0] * at[2], at[1] * at[2]);
            context.waitTicks(10);
            shot(context, "shulker");
            context.setScreen(() -> null);
            run(world, "effect clear @p", "kill @p");
            context.waitTicks(30);
            shot(context, "death");
            context.runOnClient(c -> c.player.requestRespawn());
            context.waitTicks(20);
        }
        context.waitTicks(20);
        context.setScreen(() -> new TitleScreen());
        context.waitTicks(40);
        sizes(context, "start");
        check(context.computeOnClient(c -> fits(c.currentScreen)), "all buttons of the start screen are on the screen");
        open(context, "worlds", () -> new SelectWorldScreen(new TitleScreen()));
        context.runOnClient(c -> {
            Config.MENUS.flip();
            Config.WIDGETS.flip();
            c.setScreen(new TitleScreen());
        });
        context.waitTicks(10);
        check(context.computeOnClient(c -> c.currentScreen.getClass() == TitleScreen.class), "switched off, Minecraft's own start screen is there");
        shot(context, "off");
        System.out.println("[Test] finished, " + wrong + " wrong");
    }

    private static boolean fits(Screen screen) {
        return screen.children().stream().filter(e -> e instanceof ClickableWidget).map(e -> (ClickableWidget) e).allMatch(w -> {
            boolean in = w.getX() >= 0 && w.getY() >= 0 && w.getRight() <= screen.width && w.getBottom() <= screen.height + 1;
            boolean alone = screen.children().stream().filter(e -> e instanceof ClickableWidget && e != w).map(e -> (ClickableWidget) e)
                .noneMatch(o -> o.getX() < w.getRight() && w.getX() < o.getRight() && o.getY() < w.getBottom() && w.getY() < o.getBottom());
            if (!in || !alone) {
                System.out.println("[Test] " + (in ? "covered" : "outside") + ": " + w.getMessage().getString() + " " + w.getX() + "," + w.getY() + " " + w.getWidth() + "x" + w.getHeight() + " on " + screen.width + "x" + screen.height);
            }
            return in && alone;
        });
    }

    /** The n-th button from above */
    private static void press(Screen screen, int number) {
        // By the name Minecraft gives it: the finished mod no longer has the one of the source code
        ((net.minecraft.client.gui.widget.PressableWidget) screen.children().get(number)).onPress(new net.minecraft.client.input.MouseInput(0, 0));
    }

    private static void run(TestSingleplayerContext world, String... commands) {
        for (String command : commands) {
            world.getServer().runCommand(command);
        }
    }

    private static void open(ClientGameTestContext context, String name, java.util.function.Supplier<Screen> screen) {
        context.setScreen(screen);
        context.waitTicks(12);
        shot(context, name);
    }

    private static void scale(ClientGameTestContext context, int scale) {
        context.runOnClient(c -> {
            c.options.getGuiScale().setValue(scale);
            c.onResolutionChanged();
        });
        context.waitTicks(4);
    }

    /** iPad, phone (few points high) and large */
    private static void sizes(ClientGameTestContext context, String name) {
        for (int scale : new int[] {2, 4, 3}) {
            scale(context, scale);
            context.waitTicks(6);
            shot(context, name + "-x" + scale);
        }
    }

    private static void shot(ClientGameTestContext context, String name) {
        context.takeScreenshot(name);
    }
}
