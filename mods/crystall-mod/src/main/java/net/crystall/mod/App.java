package net.crystall.mod;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import java.lang.reflect.Method;
import java.nio.charset.StandardCharsets;
import org.jspecify.annotations.Nullable;
import org.lwjgl.glfw.GLFW;

/** The way from Minecraft to the launcher around it (Natives/CrystallModLink.m). On a computer there is none. */
public final class App {
    /** Request and answer are JSON; null when it was not understood */
    public interface Link {
        @Nullable String ask(String request) throws ReflectiveOperationException;
    }

    private static final int REQUEST = 2100;
    private static @Nullable Link link;
    private static JsonObject state = new JsonObject();
    private static int ticks;

    private App() {
    }

    static void find() {
        if (!"ios".equals(System.getProperty("crystall.app"))) {
            return;
        }
        try {
            Method method = Class.forName("org.lwjgl.glfw.CallbackBridge", true, GLFW.class.getClassLoader()).getMethod("nativeClipboard", int.class, byte[].class);
            use(request -> (String) method.invoke(null, REQUEST, request.getBytes(StandardCharsets.UTF_8)));
        } catch (ReflectiveOperationException | LinkageError e) {
            Crystall.LOGGER.warn("The app does not answer: {}", e.toString());
        }
    }

    public static void use(@Nullable Link found) {
        link = found;
        state = new JsonObject();
        refresh();
    }

    public static boolean there() {
        return link != null && state.has("values");
    }

    private static @Nullable String ask(JsonObject request) {
        if (link != null) {
            try {
                return link.ask(request.toString());
            } catch (ReflectiveOperationException | LinkageError e) {
                Crystall.LOGGER.warn("The app did not answer: {}", e.toString());
                link = null;
            }
        }
        return null;
    }

    private static void ask(String name, Object value) {
        JsonObject request = new JsonObject();
        if (value instanceof Boolean b) {
            request.addProperty(name, b);
        } else {
            request.addProperty(name, String.valueOf(value));
        }
        ask(request);
    }

    /** What the app knows may change: the player opened its settings, or turned the device around */
    public static void refresh() {
        JsonObject request = new JsonObject();
        request.addProperty("ask", "state");
        String answer = ask(request);
        if (answer != null) {
            try {
                state = JsonParser.parseString(answer).getAsJsonObject();
            } catch (RuntimeException e) {
                Crystall.LOGGER.warn("The answer of the app makes no sense: {}", e.toString());
            }
        }
    }

    static void tick() {
        if (link != null && ++ticks % 40 == 0) {
            refresh();
        }
    }

    public static boolean phone() {
        return state.has("device") && state.get("device").getAsString().equals("phone");
    }

    /** How much of the screen a round corner or the camera takes: 0 left, 1 top, 2 right, 3 bottom. As part of the width or height */
    static float inset(int side) {
        String all = side % 2 == 0 ? "width" : "height";
        if (!state.has("safe") || !state.has(all) || state.get(all).getAsFloat() <= 0) {
            return 0;
        }
        return Math.clamp(state.getAsJsonArray("safe").get(side).getAsFloat() / state.get(all).getAsFloat(), 0, 0.2F);
    }

    /** The most pictures per second the screen can show */
    public static int fps() {
        return state.has("fps") ? state.get("fps").getAsInt() : 60;
    }

    public static boolean has(String key) {
        return there() && state.getAsJsonObject("values").has(key);
    }

    public static boolean on(String key) {
        return has(key) && state.getAsJsonObject("values").get(key).getAsBoolean();
    }

    public static int number(String key) {
        return has(key) ? state.getAsJsonObject("values").get(key).getAsInt() : 0;
    }

    /** Smallest and largest value */
    public static int[] range(String key) {
        var range = state.getAsJsonObject("ranges").getAsJsonArray(key);
        return new int[] {range.get(0).getAsInt(), range.get(1).getAsInt()};
    }

    public static void set(String key, boolean to) {
        state.getAsJsonObject("values").addProperty(key, to);
        JsonObject request = new JsonObject();
        request.addProperty("set", key);
        request.addProperty("to", to);
        ask(request);
    }

    public static void set(String key, int to) {
        state.getAsJsonObject("values").addProperty(key, to);
        JsonObject request = new JsonObject();
        request.addProperty("set", key);
        request.addProperty("to", to);
        ask(request);
    }

    /** controls, settings or clips */
    public static void open(String what) {
        ask("open", what);
    }

    static void keyboard(boolean shown) {
        ask("keyboard", shown);
    }

    static void touch(boolean own) {
        ask("touch", own);
    }
}
