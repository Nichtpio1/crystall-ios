package net.crystall.bench;

import java.lang.reflect.Method;
import java.util.LinkedHashMap;
import java.util.Map;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.option.CloudRenderMode;
import net.minecraft.client.option.GameOptions;
import net.minecraft.client.option.SimpleOption;
import net.minecraft.particle.ParticlesMode;

/** The settings and the shader pack the player came with, and changing them for a test. */
final class Look {
    private final Map<SimpleOption<?>, Object> before = new LinkedHashMap<>();
    private final String packBefore;

    Look(GameOptions o) {
        for (SimpleOption<?> option : new SimpleOption<?>[] {o.getViewDistance(), o.getSimulationDistance(), o.getCloudRenderMode(), o.getAo(),
            o.getEntityShadows(), o.getParticles(), leaves(o), o.getMaxFps(), o.getEnableVsync()}) {
            this.before.put(option, option.getValue());
        }
        this.packBefore = pack();
    }

    private static SimpleOption<?> leaves(GameOptions o) {
        return o.getCutoutLeaves();
    }

    @SuppressWarnings("unchecked")
    private static <T> void set(SimpleOption<?> option, T value) {
        SimpleOption<T> o = (SimpleOption<T>) option;
        if (!value.equals(o.getValue())) {
            o.setValue(value);
        }
    }

    void restore() {
        this.before.forEach(Look::set);
        select(this.packBefore);
    }

    /** measuring: as many frames as the device can. Not when the player keeps the settings. */
    void apply(Plan.Test test, boolean measuring) {
        MinecraftClient client = MinecraftClient.getInstance();
        GameOptions o = client.options;
        this.restore();
        if (test.view > 0) {
            set(o.getViewDistance(), test.view);
            set(o.getSimulationDistance(), 5);
        }
        if (test.fancy != null) {
            boolean f = test.fancy;
            set(o.getCloudRenderMode(), f ? CloudRenderMode.FANCY : CloudRenderMode.OFF);
            set(o.getAo(), f);
            set(o.getEntityShadows(), f);
            set(o.getParticles(), f ? ParticlesMode.ALL : ParticlesMode.MINIMAL);
            fancyLeaves(o, f);
        }
        if (test.pack != null) {
            select(test.pack.isEmpty() ? null : test.pack);
        }
        if (measuring) {
            set(o.getMaxFps(), 260);
            set(o.getEnableVsync(), false);
        }
        o.sendClientSettings();
        client.worldRenderer.reload();
    }

    private static void fancyLeaves(GameOptions o, boolean fancy) {
        set(o.getCutoutLeaves(), fancy);
    }

    // Crystall Metal draws shader packs itself, everywhere else it is Iris

    private static String pack() {
        try {
            Class<?> metal = find("net.crystall.metal.Shaders");
            if (metal != null) {
                return (String) metal.getMethod("selected").invoke(null);
            }
            Class<?> iris = find("net.irisshaders.iris.Iris");
            if (iris != null) {
                Object config = iris.getMethod("getIrisConfig").invoke(null);
                boolean on = (boolean) config.getClass().getMethod("areShadersEnabled").invoke(config);
                Object name = config.getClass().getMethod("getShaderPackName").invoke(config);
                return on && name instanceof java.util.Optional<?> n && n.isPresent() ? (String) n.get() : null;
            }
        } catch (ReflectiveOperationException | LinkageError e) {
            Bench.LOGGER.warn("Can't tell the shader pack", e);
        }
        return null;
    }

    private static void select(String pack) {
        if (java.util.Objects.equals(pack, pack())) {
            return;
        }
        try {
            Class<?> metal = find("net.crystall.metal.Shaders");
            if (metal != null) {
                metal.getMethod("select", String.class).invoke(null, pack);
                return;
            }
            Class<?> iris = find("net.irisshaders.iris.Iris");
            if (iris != null) {
                Object config = iris.getMethod("getIrisConfig").invoke(null);
                Method on = config.getClass().getMethod("setShadersEnabled", boolean.class);
                on.invoke(config, pack != null);
                if (pack != null) {
                    config.getClass().getMethod("setShaderPackName", String.class).invoke(config, pack);
                }
                config.getClass().getMethod("save").invoke(config);
                iris.getMethod("reload").invoke(null);
            }
        } catch (ReflectiveOperationException | LinkageError e) {
            Bench.LOGGER.warn("Can't choose the shader pack {}", pack, e);
        }
    }

    private static Class<?> find(String name) {
        try {
            return Class.forName(name);
        } catch (ClassNotFoundException | LinkageError e) {
            return null;
        }
    }
}
