package net.crystall.metal.test;

import java.lang.reflect.Method;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.Arrays;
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
            scene(context, "ground");
            run(world, "execute at @p run tp @p ~ ~45 ~ 30 25");
            ready(context);
            scene(context, "high");
            // Animals in a cave below the feet, which nobody sees
            run(world, "execute at @p run tp @p ~ ~-45 ~ 30 5");
            context.waitTicks(10);
            for (int i = 0; i < 300; i++) {
                run(world, "execute at @p rotated ~ 0 run summon cow ^" + (i % 20 - 10) + " 20 ^" + (12 + i / 20) + " {NoAI:1b,NoGravity:1b,Invulnerable:1b}");
            }
            ready(context);
            scene(context, "cows");
            run(world, "kill @e[type=cow]", "execute at @p run fill ~-3 ~-8 ~-3 ~3 ~2 ~3 water");
            ready(context);
            scene(context, "water");
        }
    }

    private static void ready(ClientGameTestContext context) {
        for (int i = 0, calm = 0; i < 90 && calm < 3; i++) {
            context.waitTicks(20);
            calm = context.computeOnClient(c -> c.worldRenderer.isTerrainRenderComplete()) ? calm + 1 : 0;
        }
    }

    private static void scene(ClientGameTestContext context, String name) {
        String[] parts = {"old", "faces+lists", "all", "all, 75 %"};
        double[][] times = new double[parts.length][3];
        String[] more = new String[parts.length];
        for (int turn = 0; turn < 3; turn++) {
            for (int p = 0; p < parts.length; p++) {
                choose(context, p);
                context.waitTicks(3);
                int t = turn, part = p;
                context.runOnClient(c -> {
                    FastDraw.squares = FastDraw.drawn = FastDraw.calls = FastDraw.foggy = FastDraw.hidden = 0;
                    times[part][t] = median(c, t == 0 ? 2.5 : 1.5, more, part);
                });
                if (turn == 0) {
                    context.takeScreenshot(name + "-" + p);
                }
            }
        }
        StringBuilder out = new StringBuilder();
        for (int p = 0; p < parts.length; p++) {
            Arrays.sort(times[p]);
            out.append(String.format("%-7s %-12s %6.2f ms = %4.0f fps  %s%n", name, parts[p], times[p][1], 1000 / times[p][1], more[p]));
        }
        choose(context, 2);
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
            Fast.entities = Fast.fog = part > 1;
            Fast.scale(part == 3 ? 75 : 100);
        });
    }

    private static double median(MinecraftClient client, double seconds, String[] more, int part) {
        try {
            Method render = MinecraftClient.class.getDeclaredMethod("render", boolean.class);
            render.setAccessible(true);
            long[] all = new long[20000];
            int n = 0;
            long start = System.nanoTime();
            while (System.nanoTime() - start < 400_000_000L) {
                render.invoke(client, false);
            }
            FastDraw.squares = FastDraw.drawn = FastDraw.calls = FastDraw.foggy = FastDraw.hidden = 0;
            start = System.nanoTime();
            for (long a = start; n < all.length && a - start < seconds * 1e9; n++) {
                render.invoke(client, false);
                long b = System.nanoTime();
                all[n] = b - a;
                a = b;
            }
            more[part] = String.format("squares %d of %d, %d calls, %d pieces in fog, %d things hidden", FastDraw.drawn / n, FastDraw.squares / n, FastDraw.calls / n, FastDraw.foggy / n, FastDraw.hidden / n);
            long[] t = Arrays.copyOf(all, n);
            Arrays.sort(t);
            return t[n / 2] / 1e6;
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException(e);
        }
    }

    private static void run(TestSingleplayerContext world, String... commands) {
        for (String c : commands) {
            world.getServer().runCommand(c);
        }
    }
}
