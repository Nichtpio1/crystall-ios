package net.crystall.metal.test;

import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.Arrays;
import net.crystall.metal.Shaders;
import net.crystall.metal.fast.Faces;
import net.crystall.metal.fast.Fast;
import net.crystall.metal.fast.FastDraw;
import net.fabricmc.fabric.api.client.gametest.v1.FabricClientGameTest;
import net.fabricmc.fabric.api.client.gametest.v1.context.ClientGameTestContext;
import net.fabricmc.fabric.api.client.gametest.v1.context.TestSingleplayerContext;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gui.screen.TitleScreen;
import net.minecraft.client.gui.screen.world.WorldCreator;

/** The same view with and without the parts of net.crystall.metal.fast, in turns: gradle runPictures -Pbench=true */
public class BenchTest implements FabricClientGameTest {
    private static final Path OUT = Path.of(System.getProperty("crystall.test.times", "times.txt"));

    @Override
    public void runTest(ClientGameTestContext context) {
        if (!Boolean.getBoolean("crystall.bench")) {
            return;
        }
        int far = Integer.getInteger("crystall.bench.far", 12);
        context.runOnClient(c -> {
            c.options.getMaxFps().setValue(260);
            c.options.getEnableVsync().setValue(false);
            c.options.getViewDistance().setValue(far);
            c.options.getSimulationDistance().setValue(5);
        });
        context.waitForScreen(TitleScreen.class);
        try (TestSingleplayerContext world = context.worldBuilder().setUseConsistentSettings(false).adjustSettings(s -> {
            s.setSeed("4242");
            s.setGameMode(WorldCreator.Mode.CREATIVE);
        }).create()) {
            run(world, "time set 1000", "weather clear", "gamerule advance_time false", "gamerule advance_weather false", "gamerule spawn_mobs false", "kill @e[type=!player]",
                "execute positioned 8 0 8 positioned over motion_blocking run tp @p ~ ~3 ~ 30 5");
            context.runOnClient(c -> {
                c.player.getAbilities().flying = true;
                c.player.sendAbilitiesUpdate();
            });
            ready(context);
            if (Shaders.packs().contains("crystall.zip")) {
                shader(context, world);
                return;
            }
            scene(context, "ground");
            run(world, "execute at @p run tp @p ~ ~45 ~ 30 25");
            ready(context);
            scene(context, "high");
            // Animals in a cave below the feet, which nobody sees
            run(world, "execute positioned 8 0 8 positioned over motion_blocking run tp @p ~ ~3 ~ 30 5");
            context.waitTicks(10);
            for (int i = 0; i < 300; i++) {
                run(world, "execute at @p rotated ~ 0 run summon cow ^" + (i % 20 - 10) + " ^-20 ^" + (12 + i / 20) + " {NoAI:1b,NoGravity:1b,Invulnerable:1b}");
            }
            ready(context);
            scene(context, "cows");
        }
    }

    /** Until no more of the world comes and all of it is built */
    private static void ready(ClientGameTestContext context) {
        for (int i = 0, calm = 0, before = 0; i < 120 && calm < 4; i++) {
            context.waitTicks(20);
            int now = context.computeOnClient(c -> c.worldRenderer.isTerrainRenderComplete() ? c.world.getChunkManager().getLoadedChunkCount() : -1);
            calm = now == before && now > 0 ? calm + 1 : 0;
            before = now;
        }
    }

    private static void scene(ClientGameTestContext context, String name) {
        String[] parts = {"old", "lists", "sides, 24", "sides, 128", "all", "all, 75 %"};
        // Many short turns: other programs on the test computer then disturb all of them alike
        int turns = 15;
        double[][] times = new double[parts.length][turns];
        String[] more = new String[parts.length];
        for (int turn = 0; turn < turns; turn++) {
            for (int i = 0; i < parts.length; i++) {
                int p = turn % 2 == 0 ? i : parts.length - 1 - i;
                choose(context, p);
                context.waitTicks(3);
                int t = turn, part = p;
                context.runOnClient(c -> {
                    FastDraw.squares = FastDraw.drawn = FastDraw.calls = FastDraw.foggy = FastDraw.hidden = 0;
                    times[part][t] = median(c, 0.35, more, part);
                });
                if (turn == 0) {
                    context.takeScreenshot(name + "-" + p);
                }
            }
        }
        StringBuilder out = new StringBuilder();
        for (int p = 0; p < parts.length; p++) {
            double[] gain = new double[turns], sorted = times[p].clone();
            for (int t = 0; t < turns; t++) {
                gain[t] = 100 * (times[0][t] / times[p][t] - 1);
            }
            Arrays.sort(gain);
            Arrays.sort(sorted);
            out.append(String.format("%-7s %-12s %6.2f ms = %4.0f fps, against old %+5.1f %% (half of the turns: %+.1f to %+.1f)  %s%n", name, parts[p], sorted[turns / 2], 1000 / sorted[turns / 2], gain[turns / 2], gain[turns / 4], gain[turns * 3 / 4], more[p]));
        }
        choose(context, 4);
        System.out.println("[Bench]\n" + out);
        try {
            Files.writeString(OUT, out, StandardOpenOption.CREATE, StandardOpenOption.APPEND);
        } catch (java.io.IOException e) {
            throw new java.io.UncheckedIOException(e);
        }
    }

    /** The Crystall shader with a smaller and smaller world: how it looks, calm and in motion, and how fast it is */
    private static void shader(ClientGameTestContext context, TestSingleplayerContext world) {
        int[] sizes = {100, 75};
        run(world, "time set 3500", "item replace entity @p weapon.mainhand with diamond_sword");
        context.runOnClient(c -> Shaders.select("crystall.zip"));
        context.waitTicks(100);
        StringBuilder out = new StringBuilder();
        for (String view : new String[]{"ground", "water"}) {
            if (view.equals("water")) {
                run(world, "execute at @p run fill ~-20 ~-3 ~-2 ~12 ~-3 ~40 water", "execute at @p run fill ~-20 ~-4 ~-2 ~12 ~-4 ~40 sand");
                context.waitTicks(60);
            }
            int turns = 1;
            double[][] times = new double[sizes.length][turns];
            String[] more = new String[sizes.length];
            for (int turn = 0; turn < turns; turn++) {
                for (int i = 0; i < sizes.length; i++) {
                    int p = turn % 2 == 0 ? i : sizes.length - 1 - i, t = turn;
                    context.runOnClient(c -> Fast.scale(sizes[p]));
                    context.waitTicks(turn == 0 ? 40 : 3);
                    if (turn == 0) {
                        context.takeScreenshot(view + "-" + sizes[p]);
                        context.runOnClient(c -> {
                            float yaw = c.player.getYaw();
                            for (int n = 0; n < 24; n++) {
                                c.player.setYaw(yaw + n * 0.4F);
                                c.player.lastYaw = yaw + n * 0.4F;
                                Picture.draw(c);
                            }
                        });
                        context.takeScreenshot(view + "-moving-" + sizes[p]);
                        context.runOnClient(c -> {
                            c.player.setYaw(c.player.getYaw() - 23 * 0.4F);
                            c.player.lastYaw = c.player.getYaw();
                        });
                    }
                    context.runOnClient(c -> {
                        System.out.println("[Steps] now " + sizes[p] + " %");
                        times[p][t] = median(c, 5, more, p);
                    });
                }
            }
            for (int p = 0; p < sizes.length; p++) {
                double[] gain = new double[turns], sorted = times[p].clone();
                for (int t = 0; t < turns; t++) {
                    gain[t] = 100 * (times[0][t] / times[p][t] - 1);
                }
                Arrays.sort(gain);
                Arrays.sort(sorted);
                out.append(String.format("%-7s %3d %%  %6.2f ms = %4.0f fps, against 100 %% %+6.1f %% (half of the turns: %+.1f to %+.1f)%n", view, sizes[p], sorted[turns / 2], 1000 / sorted[turns / 2], gain[turns / 2], gain[turns / 4], gain[turns * 3 / 4]));
            }
        }
        // Things that glow still have their line around them, with the shader and without
        run(world, "execute at @p rotated ~ 0 run summon cow ^ ^1 ^6 {NoAI:1b,NoGravity:1b,Glowing:1b}");
        context.waitTicks(30);
        context.takeScreenshot("glowing");
        context.runOnClient(c -> Shaders.select(null));
        context.waitTicks(40);
        context.takeScreenshot("glowing-plain");
        run(world, "kill @e[type=cow]");
        context.waitTicks(40);
        context.takeScreenshot("glowing-gone");
        System.out.println("[Bench]\n" + out);
        try {
            Files.writeString(OUT, out, StandardOpenOption.CREATE, StandardOpenOption.APPEND);
        } catch (java.io.IOException e) {
            throw new java.io.UncheckedIOException(e);
        }
    }

    private static void choose(ClientGameTestContext context, int part) {
        context.runOnClient(c -> {
            Fast.world(part > 0);
            Fast.faces = part > 1;
            Faces.gap = part == 2 ? 24 : 128;
            Fast.entities = Fast.fog = part > 3;
            Fast.scale(part == 5 ? 75 : 100);
        });
    }

    private static double median(MinecraftClient client, double seconds, String[] more, int part) {
            long[] all = new long[20000];
            int n = 0;
            long start = System.nanoTime();
            while (System.nanoTime() - start < 150_000_000L) {
                Picture.draw(client);
            }
            FastDraw.squares = FastDraw.drawn = FastDraw.calls = FastDraw.foggy = FastDraw.hidden = 0;
            start = System.nanoTime();
            for (long a = start; n < all.length && a - start < seconds * 1e9; n++) {
                Picture.draw(client);
                long b = System.nanoTime();
                all[n] = b - a;
                a = b;
            }
            more[part] = String.format("graphics chip %.2f ms, squares %d of %d, %d calls, %d pieces in fog, %d things hidden", net.crystall.metal.MetalDevice.gpuMillis(), FastDraw.drawn / n, FastDraw.squares / n, FastDraw.calls / n, FastDraw.foggy / n, FastDraw.hidden / n);
            long[] t = Arrays.copyOf(all, n);
            Arrays.sort(t);
            return t[n / 2] / 1e6;
    }

    private static void run(TestSingleplayerContext world, String... commands) {
        for (String c : commands) {
            world.getServer().runCommand(c);
        }
    }
}
