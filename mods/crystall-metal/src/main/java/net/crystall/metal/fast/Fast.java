package net.crystall.metal.fast;

import java.io.IOException;
import java.io.Reader;
import java.io.Writer;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Properties;
import net.crystall.metal.CM;
import net.fabricmc.loader.api.FabricLoader;

/** Draws the world with less work. It does the same with Metal, Vulkan and OpenGL; next to Sodium it stays away (FastPlugin). */
public final class Fast {
    private static final Path FILE = FabricLoader.getInstance().getConfigDir().resolve("crystall-fast.properties");
    private static final Properties VALUES = new Properties();
    /** The parts one by one, for the tests */
    public static boolean faces = true, lists = true, entities = true, fog = true, outline = true;
    private static boolean world;
    private static int scale;

    static {
        if (Files.isRegularFile(FILE)) {
            try (Reader in = Files.newBufferedReader(FILE)) {
                VALUES.load(in);
            } catch (IOException | IllegalArgumentException e) {
                CM.LOGGER.warn("{} could not be read: {}", FILE, e.toString());
            }
        }
        world = Boolean.parseBoolean(VALUES.getProperty("world", "true"));
        try {
            scale = Math.clamp(Integer.parseInt(VALUES.getProperty("scale", "-1")), -1, 100);
        } catch (NumberFormatException e) {
            scale = -1;
        }
    }

    private Fast() {
    }

    /** Whether these parts are here at all */
    public static boolean possible() {
        return FastPlugin.alone();
    }

    public static boolean world() {
        return world;
    }

    public static void world(boolean on) {
        world = on;
        save("world", "" + on);
    }

    /**
     * The size the world is drawn in, in percent. 0: as large as the graphics chip can do. Who never chose one gets the whole
     * size, but three quarters with a shader pack that puts the full size together out of several frames.
     */
    public static int scale() {
        return scale >= 0 ? scale : net.crystall.metal.ShaderRenderer.enlarges() ? 75 : 100;
    }

    public static void scale(int percent) {
        scale = percent;
        save("scale", "" + percent);
    }

    private static void save(String key, String value) {
        VALUES.setProperty(key, value);
        try {
            Files.createDirectories(FILE.getParent());
            try (Writer out = Files.newBufferedWriter(FILE)) {
                VALUES.store(out, "Crystall Metal");
            }
        } catch (IOException e) {
            CM.LOGGER.warn("{} could not be saved: {}", FILE, e.toString());
        }
    }
}
