package net.crystall.mod;

import java.io.IOException;
import java.io.Reader;
import java.io.Writer;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Properties;
import net.fabricmc.loader.api.FabricLoader;

/** What the player chose: config/crystall.properties */
public final class Config {
    private static final Properties VALUES = new Properties();
    private static final Path FILE = FabricLoader.getInstance().getConfigDir().resolve("crystall.properties");

    public static final List<Switch> LOOK = new ArrayList<>();
    public static final List<Switch> PLAY = new ArrayList<>();
    public static final Switch MENUS = new Switch(LOOK, "menus", true);
    public static final Switch WIDGETS = new Switch(LOOK, "widgets", true);
    public static final Switch CONTAINERS = new Switch(LOOK, "containers", true);
    public static final Switch HOTBAR = new Switch(LOOK, "hotbar", true);
    public static final Switch STAMPS = new Switch(LOOK, "stamps", false);
    public static final Switch SHULKER = new Switch(LOOK, "shulker", true);
    public static final Switch BRIGHT = new Switch(PLAY, "bright", false);
    public static final Switch SPRINT = new Switch(PLAY, "sprint", false);
    public static final Switch FIRE = new Switch(PLAY, "fire", true);
    public static final Switch DEATH = new Switch(PLAY, "death", true);

    private Config() {
    }

    public static final class Switch {
        public final String id;
        private final boolean usual;

        Switch(List<Switch> list, String id, boolean usual) {
            this.id = id;
            this.usual = usual;
            list.add(this);
        }

        public boolean on() {
            return Boolean.parseBoolean(VALUES.getProperty(id, "" + usual));
        }

        public void flip() {
            set(id, "" + !on());
        }
    }

    public static Switch part(List<Switch> list, String id, boolean usual) {
        return new Switch(list, id, usual);
    }

    public static String get(String id, String usual) {
        return VALUES.getProperty(id, usual);
    }

    public static float number(String id, float usual) {
        try {
            return Float.parseFloat(VALUES.getProperty(id, "" + usual));
        } catch (NumberFormatException e) {
            return usual;
        }
    }

    public static void set(String id, String value) {
        if (value == null) {
            VALUES.remove(id);
        } else {
            VALUES.setProperty(id, value);
        }
        save();
    }

    public static void load() {
        if (Files.isRegularFile(FILE)) {
            try (Reader in = Files.newBufferedReader(FILE)) {
                VALUES.load(in);
            } catch (IOException | IllegalArgumentException e) {
                Crystall.LOGGER.warn("The settings of Crystall could not be read: {}", e.toString());
            }
        }
    }

    private static void save() {
        try {
            Files.createDirectories(FILE.getParent());
            try (Writer out = Files.newBufferedWriter(FILE)) {
                VALUES.store(out, "Crystall");
            }
        } catch (IOException e) {
            Crystall.LOGGER.warn("The settings of Crystall could not be saved: {}", e.toString());
        }
    }
}
