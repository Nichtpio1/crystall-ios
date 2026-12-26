package net.crystall.mod;

import java.io.IOException;
import java.io.InputStream;
import java.io.Reader;
import java.io.Writer;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;
import java.util.Properties;
import net.fabricmc.loader.api.FabricLoader;
import org.jspecify.annotations.Nullable;

/** The Crystall shader (mods/crystall-shader): it travels inside this mod, and Crystall Metal or Iris draws it */
public final class Shader {
    public static final String PACK = "Crystall.zip";
    public static final String[] LEVELS = {"FAST", "NORMAL", "BEAUTIFUL"};
    private static final Path FOLDER = FabricLoader.getInstance().getGameDir().resolve("shaderpacks");

    private Shader() {
    }

    /** A file in shaderpacks, so the shader menus find it as well */
    static void unpack() {
        try (InputStream in = Shader.class.getResourceAsStream("/crystall-shader.zip")) {
            if (in == null) {
                return;
            }
            byte[] now = in.readAllBytes();
            Path file = FOLDER.resolve(PACK);
            if (!Files.isRegularFile(file) || !Arrays.equals(Files.readAllBytes(file), now)) {
                Files.createDirectories(FOLDER);
                Files.write(file, now);
            }
        } catch (IOException e) {
            Crystall.LOGGER.warn("The Crystall shader could not be written: {}", e.toString());
        }
    }

    private static boolean metal() {
        try {
            return FabricLoader.getInstance().isModLoaded("crystall-metal") && (boolean) Class.forName("net.crystall.metal.CM").getMethod("usable").invoke(null);
        } catch (ReflectiveOperationException | LinkageError e) {
            return false;
        }
    }

    /** Whether anybody here can draw shaders */
    public static boolean possible() {
        return (metal() || FabricLoader.getInstance().isModLoaded("iris")) && Files.isRegularFile(FOLDER.resolve(PACK));
    }

    private static Class<?> metalShaders() throws ReflectiveOperationException {
        return Class.forName("net.crystall.metal.Shaders");
    }

    private static Object irisConfig() throws ReflectiveOperationException {
        return Class.forName("net.irisshaders.iris.Iris").getMethod("getIrisConfig").invoke(null);
    }

    /** The pack that is on, null for none */
    public static @Nullable String selected() {
        try {
            if (metal()) {
                String pack = (String) metalShaders().getMethod("selected").invoke(null);
                return pack == null || pack.isEmpty() ? null : pack;
            }
            Object config = irisConfig();
            if (!(boolean) config.getClass().getMethod("areShadersEnabled").invoke(config)) {
                return null;
            }
            return (String) ((Optional<?>) config.getClass().getMethod("getShaderPackName").invoke(config)).orElse(null);
        } catch (ReflectiveOperationException | LinkageError e) {
            return null;
        }
    }

    public static boolean on() {
        return PACK.equals(selected());
    }

    public static int level() {
        return Math.clamp(Arrays.asList(LEVELS).indexOf(Config.get("shader.level", "NORMAL")), 0, 2);
    }

    /** What the levels change, as in the profiles of shaders.properties */
    private static Map<String, String> level(int level) {
        Map<String, String> all = new LinkedHashMap<>();
        all.put("GODRAYS", "" + (level > 0));
        all.put("AO", "" + (level > 0));
        all.put("WATER_CAUSTICS", "" + (level > 0));
        all.put("COLORED_SHADOWS", "" + (level > 1));
        all.put("WATER_REFLECTION", level > 0 ? "2" : "1");
        all.put("CLOUDS", level > 0 ? "2" : "1");
        all.put("SHADOW_SOFT", "" + level);
        all.put("shadowMapResolution", new String[] {"1024", "1536", "3072"}[level]);
        all.put("shadowDistance", new String[] {"64.0", "96.0", "160.0"}[level]);
        return all;
    }

    private static Properties options() {
        Properties all = new Properties();
        Path file = FOLDER.resolve(PACK + ".txt");
        if (Files.isRegularFile(file)) {
            try (Reader in = Files.newBufferedReader(file)) {
                all.load(in);
            } catch (IOException | IllegalArgumentException e) {
                Crystall.LOGGER.warn("The shader's options could not be read: {}", e.toString());
            }
        }
        return all;
    }

    public static String get(String option, String usual) {
        return options().getProperty(option, usual);
    }

    /** level: -1 off, otherwise one of LEVELS */
    public static void choose(int level) {
        if (level < 0) {
            show(null);
            return;
        }
        Config.set("shader.level", LEVELS[level]);
        Properties all = options();
        all.putAll(level(level));
        keep(all);
        show(PACK);
    }

    public static void set(String option, String value) {
        Properties all = options();
        all.setProperty(option, value);
        keep(all);
        show(selected());
    }

    private static void keep(Properties all) {
        try {
            Files.createDirectories(FOLDER);
            try (Writer out = Files.newBufferedWriter(FOLDER.resolve(PACK + ".txt"))) {
                all.store(out, null);
            }
        } catch (IOException e) {
            Crystall.LOGGER.warn("The shader's options could not be saved: {}", e.toString());
        }
    }

    /** Loads it anew, too */
    private static void show(@Nullable String pack) {
        try {
            if (metal()) {
                metalShaders().getMethod("select", String.class).invoke(null, pack);
                return;
            }
            Object config = irisConfig();
            config.getClass().getMethod("setShadersEnabled", boolean.class).invoke(config, pack != null);
            if (pack != null) {
                config.getClass().getMethod("setShaderPackName", String.class).invoke(config, pack);
            }
            config.getClass().getMethod("save").invoke(config);
            Class.forName("net.irisshaders.iris.Iris").getMethod("reload").invoke(null);
        } catch (ReflectiveOperationException | LinkageError e) {
            Crystall.LOGGER.warn("The shader could not be changed: {}", e.toString());
        }
    }
}
