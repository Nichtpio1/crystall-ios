package net.crystall.metal;

import java.io.IOException;
import java.io.Reader;
import java.io.Writer;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Properties;
import java.util.stream.Stream;
import net.crystall.metal.shaders.ShaderPack;
import net.fabricmc.loader.api.FabricLoader;
import net.minecraft.client.MinecraftClient;
import net.minecraft.text.Text;
import org.jspecify.annotations.Nullable;

/** Which shader pack is on, with which options. */
public final class Shaders {
    /** Shader packs do not work yet: the menu only shows up in the test. */
    public static final boolean READY = Boolean.getBoolean("crystall.test.packs");
    private static final Path FOLDER = FabricLoader.getInstance().getGameDir().resolve("shaderpacks");
    private static final Path CONFIG = FabricLoader.getInstance().getConfigDir().resolve("crystall-metal.properties");

    private static @Nullable String selected = read();
    private static @Nullable String dimension;
    private static boolean changed = true;

    private Shaders() {
    }

    private static @Nullable String read() {
        Properties p = load(CONFIG);
        String s = p.getProperty("shaderPack", "");
        return s.isEmpty() ? null : s;
    }

    private static Properties load(Path file) {
        Properties p = new Properties();
        if (Files.exists(file)) {
            try (Reader r = Files.newBufferedReader(file)) {
                p.load(r);
            } catch (IOException | IllegalArgumentException e) {
                CM.LOGGER.warn("Can't read {}", file, e);
            }
        }
        return p;
    }

    private static void save(Path file, Properties p) {
        try {
            Files.createDirectories(file.getParent());
            try (Writer w = Files.newBufferedWriter(file)) {
                p.store(w, null);
            }
        } catch (IOException e) {
            CM.LOGGER.warn("Can't write {}", file, e);
        }
    }

    public static Path folder() {
        try {
            Files.createDirectories(FOLDER);
        } catch (IOException e) {
            CM.LOGGER.warn("Can't make {}", FOLDER, e);
        }
        return FOLDER;
    }

    public static List<String> packs() {
        List<String> r = new ArrayList<>();
        try (Stream<Path> s = Files.list(folder())) {
            s.filter(p -> p.toString().endsWith(".zip") || Files.isDirectory(p.resolve("shaders"))).map(p -> p.getFileName().toString())
                .sorted(Comparator.comparing(String::toLowerCase)).forEach(r::add);
        } catch (IOException e) {
            CM.LOGGER.warn("Can't list {}", FOLDER, e);
        }
        return r;
    }

    public static @Nullable String selected() {
        return selected;
    }

    public static void select(@Nullable String pack) {
        selected = pack;
        Properties p = new Properties();
        p.setProperty("shaderPack", pack == null ? "" : pack);
        save(CONFIG, p);
        changed = true;
    }

    public static Map<String, String> options(String pack) {
        Map<String, String> r = new HashMap<>();
        load(FOLDER.resolve(pack + ".txt")).forEach((k, v) -> r.put((String) k, (String) v));
        return r;
    }

    public static void setOptions(String pack, Map<String, String> options) {
        Properties p = new Properties();
        p.putAll(options);
        save(FOLDER.resolve(pack + ".txt"), p);
        changed = true;
    }

    /** Before the world is drawn: loads what the player chose, or the programs of another dimension. */
    public static void beforeWorld() {
        MinecraftClient mc = MinecraftClient.getInstance();
        if (mc.world == null || !CM.usable()) {
            return;
        }
        String d = mc.world.getRegistryKey().getValue().toString();
        if (!changed && (d.equals(dimension) || selected == null)) {
            return;
        }
        boolean before = ShaderRenderer.isActive();
        changed = false;
        dimension = d;
        ShaderRenderer.unload();
        if (selected != null) {
            ShaderPack pack = null;
            try {
                long t = System.nanoTime();
                pack = new ShaderPack(FOLDER.resolve(selected), options(selected));
                ShaderRenderer.load(pack, d);
                CM.LOGGER.info("Loaded {} in {} ms", selected, (System.nanoTime() - t) / 1000000);
            } catch (Exception e) {
                CM.LOGGER.error("Shader pack {} does not work", selected, e);
                if (mc.player != null) {
                    mc.player.sendMessage(Text.literal("Shader pack " + selected + " does not work: " + e.getMessage()), false);
                }
                try {
                    if (pack != null) {
                        pack.close();
                    }
                } catch (IOException x) {
                    CM.LOGGER.warn("Closing {}", selected, x);
                }
            }
        }
        if (before || ShaderRenderer.isActive()) {
            // The chunks carry the pack's block numbers and are shaded differently
            mc.worldRenderer.reload();
        }
    }
}
