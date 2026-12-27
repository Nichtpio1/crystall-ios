package net.crystall.mod;

import java.lang.reflect.Method;
import net.fabricmc.loader.api.FabricLoader;

/** The faster world of Crystall Metal (net.crystall.metal.fast), where it is there */
public final class Speed {
    private Speed() {
    }

    private static Method method(String name, Class<?>... types) throws ReflectiveOperationException {
        return Class.forName("net.crystall.metal.fast.Fast").getMethod(name, types);
    }

    /** Not next to Sodium, and not in versions of Crystall Metal without it */
    public static boolean possible() {
        try {
            return FabricLoader.getInstance().isModLoaded("crystall-metal") && (boolean) method("possible").invoke(null);
        } catch (ReflectiveOperationException | LinkageError e) {
            return false;
        }
    }

    public static boolean world() {
        try {
            return (boolean) method("world").invoke(null);
        } catch (ReflectiveOperationException | LinkageError e) {
            return false;
        }
    }

    public static void world(boolean on) {
        try {
            method("world", boolean.class).invoke(null, on);
        } catch (ReflectiveOperationException | LinkageError e) {
            Crystall.LOGGER.warn("The faster world could not be switched: {}", e.toString());
        }
    }

    /** In percent, 0 for automatic */
    public static int scale() {
        try {
            return (int) method("scale").invoke(null);
        } catch (ReflectiveOperationException | LinkageError e) {
            return 100;
        }
    }

    public static void scale(int percent) {
        try {
            method("scale", int.class).invoke(null, percent);
        } catch (ReflectiveOperationException | LinkageError e) {
            Crystall.LOGGER.warn("The size of the world could not be changed: {}", e.toString());
        }
    }
}
