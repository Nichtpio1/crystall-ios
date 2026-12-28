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
        if (Boolean.getBoolean("crystall.bench")) {
            return;
        }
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
        if (!IRIS) {
            if (System.getenv("CRYSTALL_SPEED") != null) {
                speed(context, world);
            } else {
                pairs(context, world);
            }
            return;
        }
        lake(world);
        for (String pack : IRIS ? irisPacks() : Shaders.packs()) {
            String name = pack.replaceAll("-shaders?|\\.zip", "").toLowerCase();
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
            run(world, "tp @p @e[tag=back,limit=1]", "execute at @p run tp @p ~ ~ ~ 30 20", "kill @e[tag=back]");
            run(world, "time set 13000");
            settle(context, 40);
            picture(context, name + "-evening");
            run(world, "time set 18000");
            settle(context, 40);
            picture(context, name + "-night");
            // Among the clouds
            run(world, "execute at @p run summon marker ~ ~ ~ {Tags:[\"back\"]}", "execute at @p run tp @p ~ 275 ~ 90 0");
            settle(context, 40);
            picture(context, name + "-among-night");
            run(world, "time set 5000", "execute at @p run tp @p ~ 275 ~ 60 -15");
            settle(context, 40);
            picture(context, name + "-among-day");
            run(world, "tp @p @e[tag=back,limit=1]", "execute at @p run tp @p ~ ~ ~ 30 20", "kill @e[tag=back]");
        }
        if (!IRIS) {
            context.setScreen(() -> new net.crystall.metal.gui.ShadersScreen(null));
            context.waitTicks(5);
            context.takeScreenshot("menu");
            if (Arrays.asList(Shaders.packs().toArray()).contains("bsl-shaders.zip")) {
                context.setScreen(() -> net.crystall.metal.gui.PackScreen.open(null, "bsl-shaders.zip"));
                context.waitTicks(5);
                context.takeScreenshot("menu-pack");
            }
            context.setScreen(() -> null);
        }
        context.runOnClient(client -> select(null));
        context.waitTicks(10);
        chunks(context, world);
        context.waitTicks(20);
        picture(context, "off-again");
    }

    /** What each part of the Crystall shader costs in the size of an iPad Air. */
    private static void speed(ClientGameTestContext context, TestSingleplayerContext world) {
        int[] at = world.getServer().computeOnServer(server -> {
            var found = server.getOverworld().locateBiome(b -> b.matchesId(net.minecraft.util.Identifier.ofVanilla("cherry_grove")), new net.minecraft.util.math.BlockPos(0, 64, 0), 6400, 32, 64);
            return new int[] {found.getFirst().getX(), found.getFirst().getZ()};
        });
        context.runOnClient(client -> {
            client.options.getViewDistance().setValue(12);
            client.options.hudHidden = true;
            System.out.println("SIZE " + client.getWindow().getFramebufferWidth() + " x " + client.getWindow().getFramebufferHeight());
        });
        run(world, "tick rate 20", "tp @p " + at[0] + " 200 " + at[1]);
        context.waitTicks(500);
        run(world, "execute as @p at @s positioned over motion_blocking run tp @s ~ ~5 ~ 60 4", "time set 2500");
        context.waitTicks(500);
        String fast = "RAIN_PUDDLES=false GODRAYS=false AO=false WATER_CAUSTICS=false WATER_REFLECTION=1 CLOUDS=1 SHADOW_SOFT=0 shadowMapResolution=1024 shadowDistance=64.0";
        String own = "crystall.zip";
        // name, percent of the size, options, pack
        java.util.List<String[]> all = new java.util.ArrayList<>();
        if (System.getenv("CRYSTALL_SPEED").equals("max")) {
            // Everything as high as it goes, and then one thing less at a time. There and back: the computer is not always as fast
            String max = "COLORED_SHADOWS=true SHADOW_SOFT=2 shadowMapResolution=4096 shadowDistance=192.0 DEPTH_BLUR=true MOTION_BLUR=true SHARPEN=2";
            java.util.List<String[]> once = java.util.List.of(new String[][] {{"max", "100", max, own}, {"max old glass", "100", max, "crystall-old.zip"}, {"max", "75", max, own}, {"map 2048", "100", max + " shadowMapResolution=2048", own},
                {"plain shadows", "100", max + " COLORED_SHADOWS=false", own}, {"near shadows", "100", max + " shadowDistance=96.0", own}, {"soft 1", "100", max + " SHADOW_SOFT=1", own},
                {"no shadows", "100", max + " SHADOWS=false", own}, {"no depth blur", "100", max + " DEPTH_BLUR=false", own}, {"no motion blur", "100", max + " MOTION_BLUR=false", own},
                {"beautiful", "100", "COLORED_SHADOWS=true SHADOW_SOFT=2 shadowMapResolution=3072 shadowDistance=160.0", own},
                {"beautiful old glass", "100", "COLORED_SHADOWS=true SHADOW_SOFT=2 shadowMapResolution=3072 shadowDistance=160.0", "crystall-old.zip"}, {"normal", "100", "", own}, {"normal", "75", "", own}, {"plain", "100", null, null}});
            all.addAll(once);
            all.addAll(once.reversed());
            // A roof of colored glass, and the light under it
            run(world, "execute at @p rotated ~ 0 run fill ^-4 ^-4 ^3 ^4 ^-4 ^12 white_concrete", "execute at @p rotated ~ 0 run fill ^-4 ^-3 ^3 ^4 ^3 ^12 air",
                "execute at @p rotated ~ 0 run fill ^-4 ^1 ^3 ^-1 ^1 ^12 red_stained_glass", "execute at @p rotated ~ 0 run fill ^0 ^1 ^3 ^4 ^1 ^12 blue_stained_glass",
                "execute at @p rotated ~ 0 run fill ^-2 ^-3 ^7 ^-2 ^-1 ^7 lime_stained_glass", "execute at @p rotated ~ 0 run setblock ^2 ^-3 ^7 stone", "execute at @p rotated ~ 0 run fill ^-6 ^-3 ^5 ^-6 ^2 ^10 water");
            for (String pack : new String[] {"crystall-old.zip", own}) {
                context.runOnClient(client -> {
                    java.util.Map<String, String> options = new java.util.HashMap<>();
                    for (String o : max.replace("DEPTH_BLUR=true MOTION_BLUR=true ", "").split(" ")) {
                        options.put(o.split("=")[0], o.split("=")[1]);
                    }
                    Shaders.setOptions(pack, options);
                    net.crystall.metal.fast.Fast.scale(100);
                    select(pack);
                });
                for (int t : new int[] {2500, 6000, 11000}) {
                    run(world, "time set " + t);
                    context.waitTicks(100);
                    picture(context, "glass-" + t + (pack.equals(own) ? "-new" : "-old"));
                }
            }
            run(world, "time set 2500");
        } else if (System.getenv("CRYSTALL_SPEED").equals("ours")) {
            for (int percent : new int[] {100, 75, 50, 30}) {
                all.add(new String[] {"plain", "" + percent, null, null});
                all.add(new String[] {"normal", "" + percent, "", own});
            }
            all.addAll(java.util.List.of(new String[][] {{"fast", "75", fast, own}, {"fast", "50", fast, own},
                {"beautiful", "75", "COLORED_SHADOWS=true SHADOW_SOFT=2 shadowMapResolution=3072 shadowDistance=160.0", own}, {"beautiful", "50", "COLORED_SHADOWS=true SHADOW_SOFT=2 shadowMapResolution=3072 shadowDistance=160.0", own},
                {"no shadows", "75", "SHADOWS=false", own}, {"hard shadows", "75", "SHADOW_SOFT=0", own}, {"no clouds", "75", "CLOUDS=0", own}, {"flat clouds", "75", "CLOUDS=1", own}, {"no ao", "75", "AO=false", own},
                {"no rays", "75", "GODRAYS=false", own}, {"no bloom", "75", "BLOOM=false", own}, {"no taa", "75", "TAA=false", own}, {"no mirrors", "75", "SHINY_BLOCKS=false WATER_REFLECTION=0", own},
                {"no sharpen", "75", "SHARPEN=0", own}, {"still plants", "75", "WAVING_PLANTS=false WAVING_LEAVES=false", own}, {"normal again", "75", "", own}, {"plain again", "100", null, null}}));
        } else {
            all.add(new String[] {"plain", "100", null, null});
            for (String pack : Shaders.packs()) {
                for (String percent : pack.equals(own) ? new String[] {"75"} : new String[] {"100", "60", "35"}) {
                    all.add(new String[] {pack.replaceAll("-shaders?|\\.zip", ""), percent, "", pack});
                }
            }
            for (int far : new int[] {4, 8, 16, 20}) {
                all.add(new String[] {"far", "" + far, null, null});
                all.add(new String[] {"plain far " + far, "100", null, null});
                all.add(new String[] {"plain far " + far, "30", null, null});
                all.add(new String[] {"normal far " + far, "75", "", own});
                all.add(new String[] {"normal far " + far, "30", "", own});
            }
        }
        for (String[] one : all) {
            if (one[0].equals("far")) {
                context.runOnClient(client -> client.options.getViewDistance().setValue(Integer.parseInt(one[1])));
                context.waitTicks(Integer.parseInt(one[1]) > 12 ? 900 : 100);
                continue;
            }
            context.runOnClient(client -> {
                if (one[2] != null) {
                    java.util.Map<String, String> options = new java.util.HashMap<>();
                    for (String o : one[2].split(" ")) {
                        if (!o.isEmpty()) {
                            options.put(o.split("=")[0], o.split("=")[1]);
                        }
                    }
                    Shaders.setOptions(one[3], options);
                }
                net.crystall.metal.fast.Fast.scale(Integer.parseInt(one[1]));
                select(one[3]);
            });
            context.waitTicks(60);
            time(context, one[0] + " " + one[1] + "%");
        }
        picture(context, "speed");
    }

    /** The same views without and with the Crystall shader, for the website. */
    private static void pairs(ClientGameTestContext context, TestSingleplayerContext world) {
        String[] places = {"cherry_grove", "river", "beach", "flower_forest"};
        int[][] at = world.getServer().computeOnServer(server -> {
            net.minecraft.server.world.ServerWorld w = server.getOverworld();
            int[][] out = new int[places.length][];
            for (int i = 0; i < places.length; i++) {
                String name = places[i];
                var found = w.locateBiome(b -> b.matchesId(net.minecraft.util.Identifier.ofVanilla(name)), new net.minecraft.util.math.BlockPos(0, 64, 0), 6400, 32, 64);
                if (found != null) {
                    out[i] = new int[] {found.getFirst().getX(), found.getFirst().getZ()};
                    System.out.println("PLACE " + name + " " + found.getFirst());
                }
            }
            return out;
        });
        context.runOnClient(client -> {
            client.options.getViewDistance().setValue(12);
            client.options.hudHidden = true;
        });
        for (int i = 0; i < places.length; i++) {
            if (at[i] == null) {
                continue;
            }
            run(world, "tick rate 20", "tp @p " + at[i][0] + " 200 " + at[i][1]);
            context.waitTicks(500);
            run(world, "execute as @p at @s positioned over motion_blocking run tp @s ~ ~5 ~ 0 4");
            context.waitTicks(500);
            for (int s = 0; s < 2; s++) {
                String how = s == 0 ? "plain" : "crystall";
                context.runOnClient(client -> select(how.equals("plain") ? null : "crystall.zip"));
                run(world, "time set 2500");
                context.waitTicks(100);
                for (int yaw = 0; yaw < 360; yaw += 60) {
                    run(world, "execute as @p at @s run tp @s ~ ~ ~ " + yaw + " 4");
                    for (int[] t : new int[][] {{2500, 30}, {12300, 30}, {18000, 30}}) {
                        run(world, "time set " + t[0]);
                        context.waitTicks(t[1]);
                        picture(context, places[i] + "-" + yaw + "-" + t[0] + "-" + how);
                    }
                }
                run(world, "time set 2500", "execute as @p at @s run tp @s ~ ~ ~ 60 4");
                context.waitTicks(40);
                time(context, places[i] + " 12 chunks " + how);
            }
        }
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
                // Two seconds to get going, then six seconds are measured
                long start = System.nanoTime();
                while (System.nanoTime() - start < 2_000_000_000L) {
                    Picture.draw(client);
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
                    Picture.draw(client);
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
