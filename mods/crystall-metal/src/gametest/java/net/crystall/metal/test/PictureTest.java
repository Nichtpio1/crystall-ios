package net.crystall.metal.test;

import java.lang.reflect.Method;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.Arrays;
import net.crystall.metal.Shaders;
import net.fabricmc.fabric.api.client.gametest.v1.FabricClientGameTest;
import net.fabricmc.fabric.api.client.gametest.v1.context.ClientGameTestContext;
import net.fabricmc.fabric.api.client.gametest.v1.context.TestSingleplayerContext;
import net.fabricmc.fabric.api.client.event.lifecycle.v1.ClientTickEvents;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gui.screen.TitleScreen;
import net.minecraft.client.gui.screen.ingame.InventoryScreen;
import net.minecraft.client.gui.screen.world.LevelLoadingScreen;
import net.minecraft.client.gui.screen.world.WorldCreator;

/** Plays the same scenes with OpenGL and with Metal: the pictures must match, the frame times are compared. */
public class PictureTest implements FabricClientGameTest {
    private static final Path TIMES = Path.of(System.getProperty("crystall.test.times", "times.txt"));
    /** The CPU draws (OpenGL on GitHub's Linux machines). */
    private static final boolean IRIS = System.getenv("CRYSTALL_IRIS") != null;
    /** Two versions of the mod take turns on one computer: only the times count. */
    private static final boolean COMPARE = System.getenv("CRYSTALL_COMPARE") != null;
    private static final boolean SLOW = System.getenv("CRYSTALL_NO_TIMES") != null;

    @Override
    public void runTest(ClientGameTestContext context) {
        context.runOnClient(client -> {
            client.options.getMaxFps().setValue(260);
            client.options.getEnableVsync().setValue(false);
            // The test waits for a square of chunks, the server sends a round area: with more than 6 the corners never come
            client.options.getViewDistance().setValue(6);
        });
        context.waitForScreen(TitleScreen.class);
        context.waitTicks(40);
        picture(context, "title");
        time(context, "title");
        // Game and server take turns, and a server that is behind schedule does not generate chunks:
        // nothing is drawn while the world loads
        context.runOnClient(client -> ClientTickEvents.END_CLIENT_TICK.register(c -> {
            if (onlyLoad || c.world == null && c.currentScreen instanceof LevelLoadingScreen) {
                c.skipGameRender = true;
            }
        }));

        try (TestSingleplayerContext world = context.worldBuilder().setUseConsistentSettings(false).adjustSettings(s -> {
            s.setSeed("4242");
            s.setGameMode(WorldCreator.Mode.CREATIVE);
        }).create()) {
            run(world, "time set 1000", "weather clear", "gamerule advance_time false", "gamerule advance_weather false", "gamerule spawn_mobs false",
                "kill @e[type=!player]", "execute positioned 8 0 8 positioned over motion_blocking run tp @p ~ ~5 ~ 30 20");
            context.runOnClient(client -> {
                client.skipGameRender = false;
                client.player.getAbilities().flying = true;
                client.player.sendAbilitiesUpdate();
            });
            chunks(context, world);
            context.waitTicks(60);
            if (COMPARE) {
                time(context, "day");
                for (String pack : Shaders.packs()) {
                    context.runOnClient(client -> Shaders.select(pack));
                    context.waitTicks(10);
                    chunks(context, world);
                    context.waitTicks(40);
                    time(context, pack);
                }
                return;
            }
            if (Boolean.getBoolean("crystall.test.packs")) {
                packs(context, world);
                return;
            }
            picture(context, "day");
            time(context, "day");

            run(world, "execute at @p rotated ~ 0 run summon cow ^ ^-1 ^5 {NoAI:1b,NoGravity:1b}", "execute at @p rotated ~ 0 run summon ghast ^-6 ^2 ^14 {NoAI:1b}",
                "item replace entity @p weapon.mainhand with diamond_sword[enchantments={sharpness:5}]",
                "execute at @p rotated ~ 0 run setblock ^3 ^-1 ^5 chest", "execute at @p rotated ~ 0 run setblock ^2 ^1 ^5 red_stained_glass",
                "execute at @p rotated ~ 0 run setblock ^-2 ^ ^4 enchanting_table", "effect give @p glowing 1 0 true");
            context.waitTicks(40);
            picture(context, "things");

            context.setScreen(() -> new InventoryScreen(MinecraftClient.getInstance().player));
            context.waitTicks(20);
            picture(context, "inventory");
            context.setScreen(() -> null);

            run(world, "time set 18000", "execute at @p run tp @p ~ ~ ~ 90 -20");
            context.waitTicks(40);
            picture(context, "night");

            run(world, "time set 12800", "execute at @p run tp @p ~ ~60 ~ 90 5", "weather rain");
            context.waitTicks(120);
            picture(context, "rain");
            time(context, "rain");

            run(world, "weather clear", "execute in minecraft:the_nether run tp @p 0 70 0 0 10");
            context.waitTicks(100);
            chunks(context, world);
            context.waitTicks(40);
            picture(context, "nether");
            run(world, "execute in minecraft:the_end run tp @p 60 75 0 90 10");
            context.waitTicks(100);
            chunks(context, world);
            context.waitTicks(40);
            picture(context, "end");
        }
    }

    private static void packs(ClientGameTestContext context, TestSingleplayerContext world) {
        run(world, "execute at @p rotated ~ 0 run summon cow ^-1 ^1 ^6 {NoAI:1b,NoGravity:1b}", "execute at @p rotated ~ 0 run setblock ^2 ^1 ^5 red_stained_glass",
            "execute at @p rotated ~ 0 run fill ^-5 ^-4 ^6 ^3 ^-4 ^12 water", "execute at @p rotated ~ 0 run setblock ^1 ^2 ^6 glowstone",
            "item replace entity @p weapon.mainhand with diamond_sword");
        lake(world);
        for (String pack : IRIS ? irisPacks() : Shaders.packs()) {
            String name = pack.replaceAll("-shaders?|\\.zip", "").toLowerCase();
            if (!name.startsWith("crystall")) {
                continue;  // only for the race
            }
            night(context, world, pack, name);
            run(world, "time set 3500");
            context.runOnClient(client -> select(pack));
            context.waitTicks(10);
            chunks(context, world);
            settle(context, 80);
            picture(context, name + "-day");
            time(context, name + " day");
            // A lake with a shallow and a deep part, and plants: twice, to see them move
            run(world, "execute at @p run summon marker ~ ~ ~ {Tags:[\"back\"]}", "execute at @e[tag=lake] run tp @p ~0.5 ~ ~-1.5 0 18");
            context.waitTicks(60);
            picture(context, name + "-lake");
            context.waitTicks(25);
            picture(context, name + "-lake-later");
            // Walking shakes the view: distances have to stay right
            fly(context, false);
            context.getInput().holdKey(o -> o.backKey);
            context.waitTicks(9);
            context.takeScreenshot(name + "-lake-walking");
            context.getInput().releaseKey(o -> o.backKey);
            fly(context, true);
            // From below: the surface shows the ground, and the sky through a hole
            run(world, "execute at @e[tag=lake] run tp @p ~2 ~-5 ~9 0 -25");
            settle(context, 40);
            picture(context, name + "-under");
            // Out of the water: drops on the view, and a moment later fewer of them
            run(world, "execute at @e[tag=lake] run tp @p ~0.5 ~ ~-1.5 0 8");
            context.waitTicks(3);
            context.takeScreenshot(name + "-drops");
            context.waitTicks(20);
            context.takeScreenshot(name + "-drops-later");
            // Ice of every kind, polished stone and metal
            run(world, "execute at @e[tag=lake] run tp @p ~0.5 ~0.4 ~-17 180 14");
            context.waitTicks(80);
            picture(context, name + "-ice");
            run(world, "execute at @e[tag=lake] run tp @p ~0.5 ~ ~-1.5 0 18", "weather rain");
            context.waitTicks(260);
            picture(context, name + "-rain");
            run(world, "execute at @e[tag=lake] run tp @p ~0.5 ~0.4 ~-17 180 14");
            context.waitTicks(40);
            picture(context, name + "-rain-ice");
            run(world, "execute at @e[tag=lake] run tp @p ~0.5 ~ ~-1.5 0 -30");
            context.waitTicks(20);
            picture(context, name + "-rain-up");
            run(world, "weather clear", "time set 1200", "execute at @e[tag=lake] run tp @p ~0.5 ~ ~4.5 90 -8");
            context.waitTicks(170);
            picture(context, name + "-rainbow");
            // The clouds: up, halfway up in the evening, and far away from high above the ground
            run(world, "time set 1200", "execute at @e[tag=lake] run tp @p ~0.5 ~ ~-1.5 0 -70");
            settle(context, 60);
            picture(context, name + "-sky-up");
            run(world, "time set 12400", "execute at @e[tag=lake] run tp @p ~0.5 ~ ~-1.5 -90 -30");
            settle(context, 40);
            picture(context, name + "-sky-evening");
            run(world, "execute at @e[tag=lake] run tp @p ~0.5 ~40 ~-1.5 90 -6");
            settle(context, 60);
            picture(context, name + "-sky-far");
            // Snow instead of the ice, blocks on the right and layers on the left: in the morning and the evening
            String at = "execute at @e[tag=lake] run ";
            run(world, "time set 1200", at + "fill ~-14 ~-1 ~-46 ~14 ~-1 ~-14 snow_block", at + "fill ~-14 ~ ~-46 ~-1 ~ ~-14 snow replace air",
                at + "tp @p ~0.5 ~1 ~-11 180 16");
            settle(context, 80);
            picture(context, name + "-snow");
            run(world, "time set 12300");
            settle(context, 40);
            picture(context, name + "-snow-evening");
            run(world, at + "fill ~-14 ~ ~-46 ~-1 ~ ~-14 air replace snow", at + "fill ~-14 ~-1 ~-46 ~-5 ~-1 ~-14 ice", at + "fill ~-4 ~-1 ~-46 ~1 ~-1 ~-14 blue_ice",
                at + "fill ~2 ~-1 ~-46 ~6 ~-1 ~-14 polished_andesite", at + "fill ~7 ~-1 ~-46 ~10 ~-1 ~-14 gold_block", at + "fill ~11 ~-1 ~-46 ~14 ~-1 ~-14 grass_block");
            run(world, "tp @p @e[tag=back,limit=1]", "execute at @p run tp @p ~ ~ ~ 30 20", "kill @e[tag=back]");
            run(world, "time set 13000");
            settle(context, 40);
            picture(context, name + "-evening");
            run(world, "time set 18000");
            settle(context, 40);
            picture(context, name + "-night");
        }
        if (System.getenv("RACE") != null) race(context, world);
        if (!IRIS) {
            context.setScreen(() -> new net.crystall.metal.gui.ShadersScreen(null));
            context.waitTicks(5);
            context.takeScreenshot("menu");
            context.setScreen(() -> net.crystall.metal.gui.PackScreen.open(null, "bsl-shaders.zip"));
            context.waitTicks(5);
            context.takeScreenshot("menu-pack");
            context.setScreen(() -> null);
        }
        context.runOnClient(client -> select(null));
        context.waitTicks(10);
        chunks(context, world);
        context.waitTicks(20);
        picture(context, "off-again");
    }

    /** Two packs in turns, several times: one after the other they are never measured under the same conditions */
    private static void race(ClientGameTestContext context, TestSingleplayerContext world) {
        String ours = null, other = null;
        for (String pack : Shaders.packs()) {
            if (pack.toLowerCase().startsWith("crystall")) {
                ours = pack;
            } else if (pack.toLowerCase().startsWith("makeup")) {
                other = pack;
            }
        }
        if (IRIS || ours == null || other == null) {
            return;
        }
        String mine = ours, theirs = other;
        run(world, "time set 3500");
        for (String place : new String[] {"land", "lake"}) {
            if (place.equals("lake")) {
                run(world, "execute at @e[tag=lake] run tp @p ~0.5 ~ ~-1.5 0 18");
                context.waitTicks(40);
            }
            for (int round = 0; round < 3; round++) {
                for (int k = 0; k < 4; k++) {
                    // The last one has an eighth of the points: when it is not faster, this Mac can not measure
                    int which = (k + round) % 4;
                    context.getInput().resizeWindow(which == 3 ? 834 : 2360, which == 3 ? 580 : 1640);
                    context.runOnClient(client -> {
                        if (which != 2) {
                            java.util.Map<String, String> o = new java.util.HashMap<>();
                            String[] keys = {"GODRAYS", "AO", "WATER_CAUSTICS"};
                            for (String key : keys) {
                                o.put(key, which != 1 ? "true" : "false");
                            }
                            o.put("COLORED_SHADOWS", "false");
                            o.put("WATER_REFLECTION", which != 1 ? "2" : "1");
                            o.put("CLOUDS", which != 1 ? "2" : "1");
                            o.put("SHADOW_SOFT", which != 1 ? "1" : "0");
                            o.put("shadowMapResolution", which != 1 ? "1536" : "1024");
                            o.put("shadowDistance", which != 1 ? "96.0" : "64.0");
                            Shaders.setOptions(mine, o);
                        }
                        select(which != 2 ? mine : theirs);
                    });
                    context.waitTicks(10);
                    chunks(context, world);
                    context.waitTicks(20);
                    time(context, "race " + place + " " + (which == 0 ? "crystall normal" : which == 1 ? "crystall fast" : which == 2 ? "makeup" : "crystall small"));
                    if (round == 0) {
                        picture(context, "race-" + place + "-" + which);
                    }
                }
            }
        }
        context.getInput().resizeWindow(854, 480);
    }

    /** Packs follow the time of day over about a hundred frames. Iris is drawn by the processor in the test, with ten ticks in each frame. */
    private static void settle(ClientGameTestContext context, int ticks) {
        context.waitTicks(IRIS ? 1000 : ticks);
    }

    private static void fly(ClientGameTestContext context, boolean on) {
        context.runOnClient(client -> {
            client.player.getAbilities().flying = on;
            client.player.sendAbilitiesUpdate();
        });
        context.waitTicks(5);
    }

    private static void lake(TestSingleplayerContext world) {
        String at = "execute at @e[tag=lake] run ";
        run(world, "execute at @p align xyz run summon marker ~ ~40 ~ {Tags:[\"lake\"]}",
            at + "fillbiome ~-20 ~-10 ~-48 ~20 ~12 ~-24 plains", at + "fillbiome ~-20 ~-10 ~-23 ~20 ~12 ~0 plains", at + "fillbiome ~-20 ~-10 ~1 ~20 ~12 ~28 plains",
            at + "fill ~-14 ~-3 ~-46 ~14 ~-2 ~-14 stone", at + "fill ~-14 ~-1 ~-46 ~-5 ~-1 ~-14 ice", at + "fill ~-4 ~-1 ~-46 ~1 ~-1 ~-14 blue_ice",
            at + "fill ~2 ~-1 ~-46 ~6 ~-1 ~-14 polished_andesite", at + "fill ~7 ~-1 ~-46 ~10 ~-1 ~-14 gold_block", at + "fill ~11 ~-1 ~-46 ~14 ~-1 ~-14 grass_block",
            at + "fill ~-12 ~ ~-36 ~-11 ~7 ~-36 orange_concrete", at + "fill ~-7 ~ ~-32 ~-6 ~5 ~-32 red_concrete", at + "fill ~-2 ~ ~-38 ~0 ~8 ~-38 spruce_log",
            at + "fill ~3 ~ ~-33 ~4 ~4 ~-33 lime_concrete", at + "fill ~8 ~ ~-36 ~9 ~6 ~-36 sea_lantern", at + "setblock ~-4 ~ ~-26 campfire", at + "setblock ~5 ~ ~-27 pumpkin",
            at + "fill ~-14 ~-7 ~-6 ~14 ~-2 ~26 dirt", at + "fill ~-14 ~-1 ~-6 ~14 ~-1 ~26 grass_block",
            at + "fill ~-9 ~-2 ~3 ~9 ~-2 ~20 gravel", at + "fill ~-4 ~-6 ~8 ~9 ~-6 ~15 clay", at + "fill ~-4 ~-5 ~8 ~9 ~-2 ~15 water",
            at + "fill ~-9 ~-1 ~3 ~9 ~-1 ~20 water", at + "fill ~-14 ~ ~22 ~14 ~5 ~24 spruce_leaves[persistent=true]",
            at + "fill ~-6 ~ ~22 ~-5 ~9 ~22 spruce_log", at + "fill ~4 ~ ~22 ~5 ~9 ~22 spruce_log",
            at + "fill ~-4 ~ ~0 ~-1 ~ ~2 short_grass", at + "fill ~2 ~ ~1 ~4 ~ ~2 poppy", at + "setblock ~7 ~ ~2 glowstone");
    }

    private static volatile boolean onlyLoad;

    /** Waits until everything in view is there and drawn. */
    private static void chunks(ClientGameTestContext context, TestSingleplayerContext world) {
        run(world, "tick rate 8");
        onlyLoad = true;
        world.getClientWorld().waitForChunksDownload(1500);
        onlyLoad = false;
        context.runOnClient(client -> client.skipGameRender = false);
        try {
            world.getClientWorld().waitForChunksRender(600);
        } catch (AssertionError e) {
            // Not finished: say what is left, and go on with the picture
            context.runOnClient(client -> System.out.println("CHUNKS " + client.worldRenderer.getChunksDebugString() + ", complete " + client.worldRenderer.isTerrainRenderComplete() + ", " + client.getCurrentFps() + " fps"));
            Thread.getAllStackTraces().forEach((thread, at) -> {
                if (thread.getName().startsWith("Worker")) {
                    System.out.println("CHUNKS " + thread.getName() + " " + java.util.Arrays.stream(at).limit(14).toList());
                }
            });
        }
    }

    /** A player's report: with night vision the sky above trees turns into stripes. Look over the leaves, turn, look again. */
    private static void night(ClientGameTestContext context, TestSingleplayerContext world, String pack, String name) {
        context.runOnClient(client -> select(pack));
        context.waitTicks(10);
        run(world, "execute at @p run summon marker ~ ~ ~ {Tags:[\"back\"]}", "effect give @p night_vision 1000000 1", "weather clear");
        for (String time : new String[] {"3500", "12500", "18000"}) {
            run(world, "time set " + time, "execute at @e[tag=lake] run tp @p ~0.5 ~3 ~4 0 -2");
            settle(context, 60);
            picture(context, name + "-night-vision-" + time);
            for (int yaw = 4; yaw <= 40; yaw += 4) {
                run(world, "execute at @e[tag=lake] run tp @p ~0.5 ~3 ~4 " + yaw + " -2");
                context.waitTick();
            }
            context.takeScreenshot(name + "-night-vision-" + time + "-turned");
        }
        run(world, "weather rain", "time set 12500", "execute at @e[tag=lake] run tp @p ~0.5 ~3 ~4 0 -2");
        context.waitTicks(200);
        picture(context, name + "-night-vision-rain");
        // Far from the middle of the world with little view distance, as on a big server
        int[] view = new int[1];
        context.runOnClient(client -> view[0] = client.options.getViewDistance().getValue());
        run(world, "weather clear", "time set 12500", "tp @p 156398 200 224127 0 15");
        context.waitTicks(300);
        // Leaves to stand over, as in the report
        run(world, "tp @p 156398 120 224127 0 25", "fill 156380 114 224115 156416 114 224160 jungle_leaves[persistent=true]", "fill 156394 115 224136 156396 117 224138 jungle_leaves[persistent=true]");
        settle(context, 200);
        picture(context, name + "-far-place");
        context.runOnClient(client -> client.options.getViewDistance().setValue(3));
        settle(context, 100);
        picture(context, name + "-far-place-short");
        for (int step = 1; step <= 12; step++) {
            run(world, "execute at @p run tp @p ~0.4 ~ ~0.7 " + step * 3 + " 12");
            context.waitTick();
        }
        context.takeScreenshot(name + "-far-place-short-moving");
        run(world, "weather rain");
        context.waitTicks(200);
        picture(context, name + "-far-place-short-rain");
        // A rain picture without any gaps, as a mod or a resource pack may bring it
        context.runOnClient(client -> {
            var rain = client.getTextureManager().getTexture(net.minecraft.util.Identifier.ofVanilla("textures/environment/rain.png")).getGlTexture();
            try (var image = new net.minecraft.client.texture.NativeImage(rain.getWidth(0), rain.getHeight(0), false)) {
                image.fillRect(0, 0, image.getWidth(), image.getHeight(), 0xFFB08CC8);
                com.mojang.blaze3d.systems.RenderSystem.getDevice().createCommandEncoder().writeToTexture(rain, image);
            }
        });
        context.waitTicks(20);
        picture(context, name + "-far-place-filled-rain");
        context.runOnClient(client -> client.options.getViewDistance().setValue(view[0]));
        run(world, "weather clear", "effect clear @p night_vision", "tp @p @e[tag=back,limit=1]", "kill @e[tag=back]");
        context.waitTicks(100);
    }

    private static void picture(ClientGameTestContext context, String name) {
        context.runOnClient(client -> client.inGameHud.getChatHud().clear(false));
        context.waitTick();
        context.takeScreenshot(name);
    }

    private static java.util.List<String> irisPacks() {
        String[] files = Path.of("shaderpacks").toFile().list((d, n) -> n.endsWith(".zip"));
        Arrays.sort(files);
        return java.util.List.of(files);
    }

    /** With Iris (only for the pictures to compare with) or with Crystall Metal. */
    private static void select(String pack) {
        if (!IRIS) {
            Shaders.select(pack);
            return;
        }
        try {
            Class<?> iris = Class.forName("net.irisshaders.iris.Iris");
            Object config = iris.getMethod("getIrisConfig").invoke(null);
            config.getClass().getMethod("setShadersEnabled", boolean.class).invoke(config, pack != null);
            if (pack != null) {
                config.getClass().getMethod("setShaderPackName", String.class).invoke(config, pack);
            }
            config.getClass().getMethod("save").invoke(config);
            iris.getMethod("reload").invoke(null);
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException(e);
        }
    }

    private static void run(TestSingleplayerContext world, String... commands) {
        for (String c : commands) {
            world.getServer().runCommand(c);
        }
    }

    /** Whole frames, one after another, as fast as they come. */
    private static void time(ClientGameTestContext context, String name) {
        if (SLOW) {
            return;
        }
        String line;
        try {
            line = context.computeOnClient(client -> {
                Method render = MinecraftClient.class.getDeclaredMethod("render", boolean.class);
                render.setAccessible(true);
                // Two seconds to get going, then six seconds are measured
                long start = System.nanoTime();
                while (System.nanoTime() - start < 2_000_000_000L) {
                    render.invoke(client, false);
                }
                Method g = null;
                if (!"off".equals(System.getProperty("crystall.metal.lib", "off"))) {
                    g = Class.forName("net.crystall.metal.CM").getDeclaredMethod("gpuTime");
                    g.setAccessible(true);
                }
                double gpuSum = 0;  // of the newest frame that is done, looked up once per frame
                long[] all = new long[20000];
                int n = 0;
                start = System.nanoTime();
                for (long a = start; n < all.length && a - start < 6_000_000_000L; n++) {
                    render.invoke(client, false);
                    if (g != null) {
                        gpuSum += (long) g.invoke(null);
                    }
                    long b = System.nanoTime();
                    all[n] = b - a;
                    a = b;
                }
                long[] t = Arrays.copyOf(all, n);
                Arrays.sort(t);
                double sum = Arrays.stream(t).sum();
                double gpu = gpuSum / 1e6 / Math.max(n, 1);
                return String.format("%s: %.0f fps, median %.2f ms, slowest 1%% %.2f ms, graphics chip %.2f ms%n", name, n * 1e9 / sum, t[n / 2] / 1e6, t[n * 99 / 100] / 1e6, gpu);
            });
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException(e);
        }
        try {
            Files.writeString(TIMES, line, StandardOpenOption.CREATE, StandardOpenOption.APPEND);
        } catch (java.io.IOException e) {
            throw new java.io.UncheckedIOException(e);
        }
    }
}
