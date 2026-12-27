import java.io.File;
import java.lang.instrument.Instrumentation;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import net.minecraft.client.Minecraft;
import net.minecraft.client.Screenshot;
import net.minecraft.client.gui.screens.TitleScreen;
import net.minecraft.client.gui.screens.inventory.InventoryScreen;
import net.minecraft.world.Difficulty;
import net.minecraft.world.level.GameType;
import net.minecraft.world.level.LevelSettings;
import net.minecraft.world.level.WorldDataConfiguration;
import net.minecraft.world.level.levelgen.WorldOptions;
import net.minecraft.world.level.levelgen.presets.WorldPresets;

/** Only for the test build: plays plain Minecraft by itself and takes pictures. */
public final class Driver {
    private static Minecraft mc;
    private static final Path OUT = Path.of(System.getProperty("driver.out"));
    private static final StringBuilder TIMES = new StringBuilder();

    public static void premain(String args, Instrumentation i) {
        // Touching Minecraft's classes too early would start them in the wrong order
        start(() -> java.util.Arrays.stream(i.getAllLoadedClasses()).anyMatch(c -> c.getName().equals("net.minecraft.client.gui.screens.TitleScreen")));
    }

    /** As a mod: Minecraft is being made when it gets here */
    public static void fabric() {
        start(() -> true);
    }

    private static void start(java.util.function.BooleanSupplier ready) {
        Thread t = new Thread(() -> {
            int code = 0;
            try {
                do {
                    Thread.sleep(1000);
                } while (!ready.getAsBoolean());
                play();
                System.out.println("[Driver] finished");
            } catch (Throwable e) {
                e.printStackTrace();
                code = 3;
            }
            try {
                Files.writeString(OUT.resolve("times.txt"), TIMES);
            } catch (Exception e) {
                e.printStackTrace();
            }
            Runtime.getRuntime().halt(code);
        }, "Driver");
        t.setDaemon(true);
        t.start();
    }

    private static <T> T game(java.util.function.Supplier<T> s) throws Exception {
        CompletableFuture<T> f = new CompletableFuture<>();
        mc.execute(() -> {
            try {
                f.complete(s.get());
            } catch (Throwable e) {
                f.completeExceptionally(e);
            }
        });
        return f.get(120, TimeUnit.SECONDS);
    }

    private static void until(String what, java.util.function.BooleanSupplier ok) throws Exception {
        long end = System.nanoTime() + 180_000_000_000L;
        while (!game(ok::getAsBoolean)) {
            if (System.nanoTime() > end) {
                throw new IllegalStateException("Waited too long for " + what);
            }
            Thread.sleep(250);
        }
        System.out.println("[Driver] " + what);
    }

    private static void picture(String name) throws Exception {
        File folder = new File(mc.gameDirectory, "screenshots");
        java.util.Set<String> before = java.util.Set.of(folder.list() == null ? new String[0] : folder.list());
        game(() -> {
            Screenshot.grab(mc, false);
            return 0;
        });
        for (int k = 0; k < 100; k++) {
            Thread.sleep(200);
            String[] now = folder.list();
            for (String n : now == null ? new String[0] : now) {
                if (!before.contains(n)) {
                    Thread.sleep(400);
                    Files.move(folder.toPath().resolve(n), OUT.resolve(name + ".png"));
                    System.out.println("[Driver] picture " + name);
                    return;
                }
            }
        }
        throw new IllegalStateException("No picture for " + name);
    }

    private static void command(String c) throws Exception {
        var server = mc.getSingleplayerServer();
        CompletableFuture<Void> f = new CompletableFuture<>();
        server.execute(() -> {
            server.getCommands().performPrefixedCommand(server.createCommandSourceStack(), c);
            f.complete(null);
        });
        f.get(60, TimeUnit.SECONDS);
    }

    /** Daylight on the platform, as the server knows it and as the game shows it: a mod that only draws can't change the first */
    private static void light(String name) throws Exception {
        for (int[] p : new int[][]{{-10, -10}, {10, -10}, {0, 10}}) {
            var at = new net.minecraft.core.BlockPos(p[0], 151, p[1]);
            var server = mc.getSingleplayerServer();
            CompletableFuture<Integer> f = new CompletableFuture<>();
            server.execute(() -> f.complete(server.overworld().getBrightness(net.minecraft.world.level.LightLayer.SKY, at)));
            System.out.println("[Driver] " + name + " daylight at " + at.toShortString() + ": server " + f.get(60, TimeUnit.SECONDS) + ", game "
                + game(() -> mc.level.getBrightness(net.minecraft.world.level.LightLayer.SKY, at)));
        }
    }

    private static void speed(String name) throws Exception {
        long sum = 0;
        Thread main = game(Thread::currentThread);
        java.util.Map<String, Integer> busy = new java.util.HashMap<>();
        for (int k = 0; k < 5; k++) {
            // Without input Minecraft slows itself down after a minute
            game(() -> {
                mc.getFramerateLimitTracker().onInputReceived();
                return 0;
            });
            for (int n = 0; n < 25; n++) {
                Thread.sleep(40);
                StringBuilder at = new StringBuilder();
                StackTraceElement[] stack = main.getStackTrace();
                for (int d = 0; d < Math.min(4, stack.length); d++) {
                    at.append(d == 0 ? "" : " < ").append(stack[d].getClassName().replaceAll(".*\\.", "")).append('.').append(stack[d].getMethodName());
                }
                busy.merge(at.toString(), 1, Integer::sum);
            }
            sum += game(mc::getFps);
        }
        busy.entrySet().stream().sorted((a, b) -> b.getValue() - a.getValue()).limit(4)
            .forEach(e -> System.out.println("[Driver] " + name + " busy " + e.getValue() + " of 125: " + e.getKey()));
        String line = name + ": " + sum / 5 + " fps";
        TIMES.append(line).append('\n');
        System.out.println("[Driver] " + line);
    }

    /** Every pack in the folder, chosen as a player would, but without the menu */
    private static void packs() throws Exception {
        File[] files = new File(mc.gameDirectory, "shaderpacks").listFiles((d, n) -> n.endsWith(".zip"));
        if (files == null || files.length == 0) {
            return;
        }
        java.util.Arrays.sort(files);
        Class<?> shaders = Class.forName("net.crystall.metal.Shaders", true, Minecraft.class.getClassLoader());
        Class<?> renderer = Class.forName("net.crystall.metal.ShaderRenderer", true, Minecraft.class.getClassLoader());
        game(() -> {
            mc.gui.setScreen(null);
            return 0;
        });
        // Something that moves and shines through: the shadows and the late passes have work
        for (String c : new String[]{"weather clear", "effect give @a night_vision 1", "tp @a 0 152.5 -4 0 12", "gamemode spectator @a"}) {
            command(c);
        }
        for (File f : files) {
            String name = f.getName().replace(".zip", "");
            command("time set 2000");
            game(() -> {
                try {
                    shaders.getMethod("select", String.class).invoke(null, f.getName());
                } catch (ReflectiveOperationException e) {
                    throw new IllegalStateException(e);
                }
                return 0;
            });
            Thread.sleep(20000);
            boolean on = (boolean) renderer.getMethod("isActive").invoke(null);
            String line = "pack " + name + (on ? " is on" : " IS NOT ON");
            TIMES.append(line).append('\n');
            System.out.println("[Driver] " + line);
            if (!on) {
                continue;
            }
            command("tp @a 0 152.5 -4 0 12");
            Thread.sleep(2000);
            picture(name + "-day");
            speed(name + "-day");
            command("tp @a 0 175 -30 0 35");
            Thread.sleep(4000);
            picture(name + "-far");
            command("tp @a 0 152.5 -4 30 -10");
            Thread.sleep(1500);
            picture(name + "-sky");
            command("gamemode creative @a");
            command("tp @a 0 151 -2 0 8");
            Thread.sleep(2000);
            picture(name + "-hand");
            command("gamemode spectator @a");
            command("tp @a 0 152.5 -4 0 12");
            command("time set 18000");
            Thread.sleep(3000);
            picture(name + "-night");
            if (!(boolean) renderer.getMethod("isActive").invoke(null)) {
                TIMES.append("pack ").append(name).append(" WAS TURNED OFF\n");
            }
        }
        game(() -> {
            try {
                shaders.getMethod("select", String.class).invoke(null, (Object) null);
            } catch (ReflectiveOperationException e) {
                throw new IllegalStateException(e);
            }
            return 0;
        });
        Thread.sleep(8000);
        picture("after");
    }

    private static void play() throws Exception {
        for (int k = 0; (mc = Minecraft.getInstance()) == null; k++) {
            if (k > 600) {
                throw new IllegalStateException("Minecraft did not start");
            }
            Thread.sleep(200);
        }
        until("title screen", () -> mc.gui.screen() instanceof TitleScreen && mc.gui.overlay() == null);
        Thread.sleep(3000);
        picture("title");
        speed("title");
        game(() -> {
            LevelSettings settings = new LevelSettings(
                "test", GameType.CREATIVE, new LevelSettings.DifficultySettings(Difficulty.PEACEFUL, false, false), true, WorldDataConfiguration.DEFAULT
            );
            mc.createWorldOpenFlows().createFreshLevel("test", settings, new WorldOptions(26L, true, false), WorldPresets::createNormalWorldDimensions, new TitleScreen());
            return 0;
        });
        until("in the world", () -> mc.player != null && mc.level != null && mc.gui.screen() == null);
        for (String c : new String[]{
            "time set 6000", "weather clear", "gamemode spectator @a", "forceload add -32 -32 32 32", "fill -12 150 -12 12 150 12 grass_block",
            "fill -3 151 6 3 153 6 glass", "fill -8 151 4 -6 151 6 water", "setblock 5 151 4 glowstone", "setblock -4 151 3 chest", "setblock 4 151 2 red_stained_glass",
            "setblock 6 151 1 oak_leaves", "setblock 2 151 3 torch", "setblock -2 151 3 poppy", "setblock 0 151 4 white_bed", "setblock 7 151 5 enchanting_table",
            "summon cow -1 151 5 {NoAI:1b,Rotation:[150f,0f]}", "summon villager 2 151 5 {NoAI:1b,Rotation:[180f,0f]}", "summon armor_stand -3 151 5 {Rotation:[180f,0f]}",
            "item replace entity @e[type=armor_stand] armor.head with diamond_helmet[enchantments={protection:1}]",
            "summon item_frame 3 152 5 {Facing:2b,Invulnerable:1b,Item:{id:\"minecraft:compass\",count:1}}", "tp @a 0 152.5 -4 0 12"
        }) {
            command(c);
            if (c.startsWith("forceload") && !Boolean.getBoolean("driver.hurry")) {
                Thread.sleep(8000); // the light of new pieces of the world comes last
            }
        }
        Thread.sleep(15000);
        light("day");
        command("time set 6000");
        Thread.sleep(500);
        picture("day");
        speed("day");
        command("tp @a 0 152.5 -4 30 -10");
        Thread.sleep(1500);
        picture("sky");
        command("tp @a 0 175 -30 0 35");
        Thread.sleep(6000);
        picture("far");
        speed("far");
        command("time set 18000");
        command("tp @a 0 152.5 -4 0 12");
        Thread.sleep(3000);
        picture("night");
        command("time set 6000");
        command("gamemode creative @a");
        command("give @a diamond_sword");
        command("give @a grass_block 12");
        command("tp @a 0 151 -2 0 8");
        Thread.sleep(2000);
        picture("hand");
        // One icon after the other: a new one must not wipe those that are there
        for (String item : new String[]{"apple 34", "torch 7", "oak_planks 8", "compass", "chest 2", "iron_pickaxe"}) {
            command("give @a " + item);
            Thread.sleep(400);
        }
        Thread.sleep(1000);
        picture("icons");
        game(() -> {
            mc.gui.setScreen(new InventoryScreen(mc.player));
            return 0;
        });
        Thread.sleep(1500);
        picture("inventory");
        packs();
    }
}
