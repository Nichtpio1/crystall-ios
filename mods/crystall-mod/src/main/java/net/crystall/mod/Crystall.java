package net.crystall.mod;

import com.mojang.logging.LogUtils;
import net.crystall.mod.gui.HudScreen;
import net.crystall.mod.gui.SettingsScreen;
import net.fabricmc.api.ClientModInitializer;
import net.fabricmc.loader.api.FabricLoader;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gui.screen.Screen;
import net.minecraft.client.option.KeyBinding;
import net.minecraft.text.Text;
import net.minecraft.util.Identifier;
import org.lwjgl.glfw.GLFW;
import org.slf4j.Logger;

public final class Crystall implements ClientModInitializer {
    public static final Logger LOGGER = LogUtils.getLogger();
    private static final KeyBinding.Category KEYS = KeyBinding.Category.create(Identifier.of("crystall", "keys"));
    public static final KeyBinding ZOOM = new KeyBinding("crystall.key.zoom", GLFW.GLFW_KEY_Z, KEYS);
    public static final KeyBinding BRIGHT = new KeyBinding("crystall.key.bright", GLFW.GLFW_KEY_B, KEYS);
    public static final KeyBinding SETTINGS = new KeyBinding("crystall.key.settings", GLFW.GLFW_KEY_UNKNOWN, KEYS);
    public static final KeyBinding HUD = new KeyBinding("crystall.key.hud", GLFW.GLFW_KEY_UNKNOWN, KEYS);
    public static final KeyBinding[] ALL = {ZOOM, BRIGHT, SETTINGS, HUD};

    @Override
    public void onInitializeClient() {
        Config.load();
        App.find();
        Shader.unpack();
    }

    /** Twenty times a second */
    public static void tick(MinecraftClient client) {
        App.tick();
        Touch.tick(client);
        if (client.player == null) {
            return;
        }
        while (BRIGHT.wasPressed()) {
            Config.BRIGHT.flip();
            client.inGameHud.setOverlayMessage(Text.literal(Words.of("bright") + ": " + Words.of(Config.BRIGHT.on() ? "on" : "off")), false);
        }
        while (SETTINGS.wasPressed()) {
            client.setScreen(new SettingsScreen(null));
        }
        while (HUD.wasPressed()) {
            client.setScreen(new HudScreen(null));
        }
        if (Config.SPRINT.on() && client.currentScreen == null && !client.options.getSprintToggled().getValue()) {
            client.options.sprintKey.setPressed(true);
        }
    }

    /** The shader menu of whoever draws: Crystall Metal or Iris. null when nobody offers one */
    public static Screen shaders(Screen parent) {
        try {
            if (FabricLoader.getInstance().isModLoaded("crystall-metal")
                && (boolean) Class.forName("net.crystall.metal.CM").getMethod("usable").invoke(null)) {
                return (Screen) Class.forName("net.crystall.metal.gui.ShadersScreen").getConstructor(Screen.class).newInstance(parent);
            }
            if (FabricLoader.getInstance().isModLoaded("iris")) {
                Class<?> api = Class.forName("net.irisshaders.iris.api.v0.IrisApi");
                return (Screen) api.getMethod("openMainIrisScreenObj", Object.class).invoke(api.getMethod("getInstance").invoke(null), parent);
            }
        } catch (ReflectiveOperationException | LinkageError e) {
            LOGGER.warn("No shader menu: {}", e.toString());
        }
        return null;
    }

    /** The list of mods, when the mod Mod Menu is there */
    public static Screen mods(Screen parent) {
        if (!FabricLoader.getInstance().isModLoaded("modmenu")) {
            return null;
        }
        try {
            return (Screen) Class.forName("com.terraformersmc.modmenu.api.ModMenuApi").getMethod("createModsScreen", Screen.class).invoke(null, parent);
        } catch (ReflectiveOperationException | LinkageError e) {
            return null;
        }
    }
}
