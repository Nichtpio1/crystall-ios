package net.crystall.bench;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import net.fabricmc.loader.api.FabricLoader;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.gui.screen.TitleScreen;
import net.minecraft.client.network.ClientPlayerEntity;
import net.minecraft.client.world.ClientWorld;
import net.minecraft.resource.DataConfiguration;
import net.minecraft.resource.featuretoggle.FeatureFlags;
import net.minecraft.server.integrated.IntegratedServer;
import net.minecraft.util.math.Vec3d;
import net.minecraft.world.Difficulty;
import net.minecraft.world.GameMode;
import net.minecraft.world.gen.GeneratorOptions;
import net.minecraft.world.gen.WorldPresets;
import net.minecraft.world.level.LevelInfo;
import net.minecraft.world.rule.GameRules;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Makes a world of its own (always the same one), flies the same way through it once for every test and measures the frames.
 * Runs only when Crystall gives it a plan; without one the mod does nothing.
 */
public final class Bench {
    static final Logger LOGGER = LoggerFactory.getLogger("Crystall Benchmark");
    private static final long SEED = 4242;
    private static final double LAP = 26;

    private enum Step { OFF, TITLE, ENTER, LOAD, LAP, SETTLE, FLY, DONE }

    private static Step step = Step.OFF;
    private static Path folder;
    private static Plan plan;
    private static Plan.Report report;
    private static Look look;
    private static Path3 way;
    private static int test;
    private static int ticks;
    private static int still;
    private static int chunks;
    private static long since;
    private static long last;
    private static long[] frames = new long[60_000];
    private static int count;
    private static double angle;

    static {
        String file = System.getProperty("crystall.benchmark");
        if (file != null && !file.isEmpty()) {
            try {
                plan = Plan.read(Path.of(file));
                folder = Path.of(file).toAbsolutePath().getParent();
                report = new Plan.Report();
                report.minecraft = FabricLoader.getInstance().getModContainer("minecraft").map(m -> m.getMetadata().getVersion().getFriendlyString()).orElse("");
                report.date = System.currentTimeMillis();
                step = Step.TITLE;
            } catch (IOException | RuntimeException e) {
                LOGGER.error("Can't read the plan", e);
            }
        }
    }

    private Bench() {
    }

    private static void go(Step next) {
        step = next;
        ticks = 0;
        still = 0;
        chunks = -1;
        since = System.nanoTime();
    }

    public static void tick() {
        if (step == Step.OFF) {
            return;
        }
        MinecraftClient client = MinecraftClient.getInstance();
        ticks++;
        if (step == Step.TITLE) {
            if (client.currentScreen instanceof TitleScreen && client.getOverlay() == null && ticks > 20) {
                enter(client);
            } else if (client.world != null) {
                step = Step.OFF; // the player went somewhere else
            }
            return;
        }
        if (step == Step.ENTER) {
            if (client.player != null && client.world != null && client.currentScreen == null) {
                prepare(client);
            } else if (client.currentScreen instanceof TitleScreen && ticks > 200) {
                stop();
            }
            return;
        }
        if (client.world == null || client.player == null) {
            stop(); // left the world in the middle
            return;
        }
        // A game nobody touches is slowed down after a minute
        client.getInactivityFpsLimiter().onInput();
        client.getToastManager().clear();
        if (step == Step.DONE) {
            return;
        }
        if (client.currentScreen != null || client.getOverlay() != null) {
            // A menu is open: the test starts again when it is closed
            if (step == Step.FLY || step == Step.SETTLE) {
                go(Step.SETTLE);
            }
            ticks = 0;
            return;
        }
        switch (step) {
            case LOAD -> {
                if (loaded(client, 40, 1800)) {
                    way = new Path3(client.world);
                    go(Step.LAP);
                }
            }
            case LAP -> {
                // Once around without measuring: the land is made, and Java has warmed up
                if (seconds() > 12) {
                    begin(client);
                }
            }
            case SETTLE -> {
                if (ticks > 50 && loaded(client, 15, 900)) {
                    count = 0;
                    last = 0;
                    go(Step.FLY);
                }
            }
            case FLY -> {
                if (seconds() >= plan.seconds) {
                    measured();
                    test++;
                    if (test < plan.tests.size()) {
                        begin(client);
                    } else {
                        finish(client);
                    }
                }
            }
            default -> {
            }
        }
    }

    private static double seconds() {
        return (System.nanoTime() - since) / 1e9;
    }

    private static void enter(MinecraftClient client) {
        go(Step.ENTER);
        look = new Look(client.options);
        client.options.pauseOnLostFocus = false;
        String name = "crystall-benchmark-" + report.minecraft;
        if (client.getLevelStorage().levelExists(name)) {
            client.createIntegratedServerLoader().start(name, () -> client.setScreen(new TitleScreen()));
            return;
        }
        LevelInfo info = new LevelInfo("Crystall Benchmark", GameMode.SPECTATOR, false, Difficulty.PEACEFUL, true,
            new GameRules(FeatureFlags.DEFAULT_ENABLED_FEATURES), DataConfiguration.SAFE_MODE);
        client.createIntegratedServerLoader().createAndStart(name, info, new GeneratorOptions(SEED, true, false), WorldPresets::createDemoOptions, client.currentScreen);
    }

    private static void prepare(MinecraftClient client) {
        IntegratedServer server = client.getServer();
        // The name of a rule depends on the version: the other one only leaves a line in the log
        for (String command : new String[] {"gamemode spectator @a", "time set 2500", "weather clear", "gamerule doDaylightCycle false", "gamerule advance_time false",
            "gamerule doWeatherCycle false", "gamerule advance_weather false", "gamerule doMobSpawning false", "gamerule spawn_mobs false",
            "kill @e[type=!player]", "tp @a 0 140 0 0 20"}) {
            server.execute(() -> command(server, command));
        }
        Plan.Test first = new Plan.Test();
        first.view = Math.max(8, client.options.getViewDistance().getValue());
        first.pack = "";
        for (Plan.Test t : plan.tests) {
            first.view = Math.max(first.view, t.view);
        }
        report.running = "prepare";
        Plan.write(folder.resolve("result.json"), report);
        look.apply(first, true);
        go(Step.LOAD);
    }

    private static void command(IntegratedServer server, String command) {
        server.getCommandManager().parseAndExecute(server.getCommandSource().withSilent(), command);
    }

    /** Everything in view is there and drawn, for so many ticks; or it takes too long. */
    private static boolean loaded(MinecraftClient client, int ticksStill, int most) {
        int now = client.world.getChunkManager().getLoadedChunkCount();
        still = now == chunks && now > 60 && client.worldRenderer.isTerrainRenderComplete() ? still + 1 : 0;
        chunks = now;
        return still >= ticksStill || ticks > most;
    }

    private static void begin(MinecraftClient client) {
        Plan.Test t = plan.tests.get(test);
        LOGGER.info("Test {} of {}: {}", test + 1, plan.tests.size(), t.name);
        report.running = t.id;
        Plan.write(folder.resolve("result.json"), report);
        look.apply(t, true);
        angle = 0;
        go(Step.SETTLE);
    }

    private static void measured() {
        Plan.Test t = plan.tests.get(test);
        Plan.Result r = new Plan.Result();
        r.id = t.id;
        r.name = t.name;
        r.limit = Integer.getInteger("UIScreen.maximumFramesPerSecond", 0);
        r.heat = heat();
        int n = count;
        if (n > 0) {
            long[] sorted = Arrays.copyOf(frames, n);
            double sum = 0;
            for (long f : sorted) {
                sum += f;
            }
            Arrays.sort(sorted);
            int slow = Math.max(1, n / 100);
            double worst = 0;
            for (int i = n - slow; i < n; i++) {
                worst += sorted[i];
            }
            r.fps = round(n * 1e9 / sum);
            r.low = round(slow * 1e9 / worst);
        }
        report.results.add(r);
        LOGGER.info("{}: {} fps, slowest hundredth {} fps", r.name, r.fps, r.low);
    }

    private static double round(double v) {
        return Math.round(v * 10) / 10.0;
    }

    /** Crystall writes it next to the plan whenever iOS reports a change. */
    private static int heat() {
        try {
            return Integer.parseInt(Files.readString(folder.resolve("heat")).strip());
        } catch (IOException | NumberFormatException e) {
            return -1;
        }
    }

    private static void finish(MinecraftClient client) {
        report.running = null;
        report.done = true;
        Plan.write(folder.resolve("result.json"), report);
        look.restore();
        client.options.write();
        go(Step.DONE);
        client.setScreen(new ResultScreen(plan, report));
    }

    /** From the list at the end: these settings stay. null: everything as it was. */
    static void leave(Plan.Test taken) {
        MinecraftClient client = MinecraftClient.getInstance();
        if (taken != null) {
            look.apply(taken, false);
            report.taken = taken.id;
            Plan.write(folder.resolve("result.json"), report);
        }
        step = Step.OFF;
        client.options.write();
        client.disconnect(ClientWorld.QUITTING_MULTIPLAYER_TEXT);
    }

    private static void stop() {
        LOGGER.info("The benchmark was ended early");
        report.running = null;
        Plan.write(folder.resolve("result.json"), report);
        if (step != Step.DONE) {
            look.restore();
            MinecraftClient.getInstance().options.write();
        }
        step = Step.OFF;
    }

    public static void frame() {
        if (step != Step.LAP && step != Step.SETTLE && step != Step.FLY) {
            return;
        }
        MinecraftClient client = MinecraftClient.getInstance();
        ClientPlayerEntity player = client.player;
        if (player == null || way == null || client.currentScreen != null) {
            last = 0;
            return;
        }
        long now = System.nanoTime();
        if (step == Step.FLY) {
            if (last != 0 && count < frames.length) {
                frames[count++] = now - last;
            }
            last = now;
        }
        if (step != Step.SETTLE) {
            angle = 2 * Math.PI * seconds() / (step == Step.LAP ? 12 : LAP);
        }
        double x = Path3.x(angle);
        double y = way.y(angle);
        double z = Path3.z(angle);
        float yaw = Path3.yaw(angle);
        float pitch = Path3.pitch(angle);
        player.setVelocity(Vec3d.ZERO);
        player.setPosition(x, y, z);
        player.setYaw(yaw);
        player.setPitch(pitch);
        // Nothing to blend with where it was a tick ago
        player.lastX = player.lastRenderX = x;
        player.lastY = player.lastRenderY = y;
        player.lastZ = player.lastRenderZ = z;
        player.lastYaw = yaw;
        player.lastPitch = pitch;
        player.setHeadYaw(yaw);
        player.lastHeadYaw = yaw;
    }

    /** true: the game's own overlay stays away. */
    public static boolean overlay(DrawContext context) {
        if (step == Step.OFF || step == Step.TITLE || step == Step.ENTER) {
            return false;
        }
        if (step == Step.DONE) {
            return true;
        }
        MinecraftClient client = MinecraftClient.getInstance();
        boolean running = step == Step.SETTLE || step == Step.FLY;
        String text = running
            ? (test + 1) + " / " + plan.tests.size() + "   " + plan.tests.get(test).name
            : plan.word("prepare", "Preparing the world");
        if (step == Step.FLY) {
            text += "   " + client.getCurrentFps() + " FPS";
        }
        int width = Math.max(150, client.textRenderer.getWidth(text) + 20);
        int left = (context.getScaledWindowWidth() - width) / 2;
        context.fill(left, 6, left + width, 27, 0xB0101018);
        context.drawCenteredTextWithShadow(client.textRenderer, text, left + width / 2, 11, 0xFFFFFFFF);
        double part = step == Step.FLY ? Math.min(1, seconds() / plan.seconds) : 0;
        double all = running ? (test + part) / plan.tests.size() : 0;
        context.fill(left, 25, left + (int) (width * all), 27, 0xFFC99AF2);
        return true;
    }
}
