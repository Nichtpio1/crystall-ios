package net.crystall.mod;

import java.util.HashMap;
import java.util.Map;
import net.minecraft.client.MinecraftClient;
import net.minecraft.text.Text;

/** Everything the mod says, in English and German */
public final class Words {
    private static final Map<String, String[]> ALL = new HashMap<>();

    private Words() {
    }

    private static void put(String id, String en, String de) {
        ALL.put(id, new String[] {en, de});
    }

    static {
        put("on", "On", "An");
        put("off", "Off", "Aus");
        put("continue", "Continue", "Weiterspielen");
        put("mods", "Mods", "Mods");
        put("shaders", "Shaders", "Shader");
        put("hud", "HUD", "HUD");
        put("settings", "Crystall", "Crystall");
        put("back", "Back", "Zurück");
        put("done", "Done", "Fertig");
        put("reset", "Reset", "Zurücksetzen");
        put("look", "Look", "Aussehen");
        put("play", "Playing", "Spielen");
        put("keys", "Keys", "Tasten");
        put("menus", "New start and pause menus", "Neues Start- und Pausemenü");
        put("menus.more", "Your last world or server is one tap away.", "Deine letzte Welt oder dein letzter Server ist einen Tipp entfernt.");
        put("widgets", "New buttons everywhere", "Neue Knöpfe überall");
        put("widgets.more", "Buttons, sliders, text fields, tabs and tooltips in all menus.", "Knöpfe, Regler, Textfelder, Reiter und Infotexte in allen Menüs.");
        put("containers", "Dark inventories", "Dunkle Inventare");
        put("containers.more", "Chests, crafting table, furnace and all the others.", "Truhen, Werkbank, Ofen und alle anderen.");
        put("hotbar", "New hotbar", "Neue Schnellleiste");
        put("hotbar.more", "With a slim experience bar.", "Mit schmaler Erfahrungsleiste.");
        put("stamps", "Time in the chat", "Uhrzeit im Chat");
        put("stamps.more", "Shows when each message came.", "Zeigt, wann jede Nachricht kam.");
        put("shulker", "Look into shulker boxes", "In Shulkerkisten schauen");
        put("shulker.more", "Their items show up in the tooltip.", "Der Inhalt steht im Infotext.");
        put("bright", "Full brightness", "Volle Helligkeit");
        put("bright.more", "Caves and nights without darkness.", "Höhlen und Nächte ohne Dunkelheit.");
        put("sprint", "Always sprint", "Immer sprinten");
        put("sprint.more", "Walking forward is enough.", "Vorwärts laufen reicht.");
        put("fire", "Lower fire", "Niedrigeres Feuer");
        put("fire.more", "You see more while you burn.", "Du siehst mehr, während du brennst.");
        put("death", "Place of death", "Todesort");
        put("death.more", "The death screen shows the coordinates.", "Der Todesbildschirm zeigt die Koordinaten.");
        put("keys.hint", "Change them under Options, Controls. Playing by touch: add a button with the key to your touch controls.", "Ändern unter Optionen, Steuerung. Beim Spielen mit den Fingern: Leg dir in der Touch-Steuerung einen Knopf mit der Taste an.");
        put("key.none", "not set", "nicht belegt");
        put("died", "You died at %s", "Gestorben bei %s");
        put("hud.hint", "Drag to move, tap to switch on or off", "Ziehen zum Verschieben, Tippen für an oder aus");
        put("hud.edit", "Arrange the HUD", "HUD anordnen");
        put("hud.fps", "Frames per second", "Bilder pro Sekunde");
        put("hud.place", "Position", "Position");
        put("hud.time", "Day and time", "Tag und Uhrzeit");
        put("hud.ping", "Ping", "Ping");
        put("hud.armor", "Armor and tool", "Rüstung und Werkzeug");
        put("hud.effects", "Effects", "Effekte");
        put("hud.keys", "Pressed keys", "Gedrückte Tasten");
        put("day", "Day %s", "Tag %s");
        put("server", "Server", "Server");
        put("world", "World", "Welt");
        put("now", "just now", "gerade eben");
        put("minutes", "%s min ago", "vor %s min");
        put("hours", "%s h ago", "vor %s h");
        put("yesterday", "yesterday", "gestern");
        put("days", "%s days ago", "vor %s Tagen");
        put("nothing", "Nothing played yet", "Noch nichts gespielt");
        put("speed", "Speed", "Tempo");
        put("touch", "Touch", "Touch");
        put("shader", "Shader", "Shader");
        put("auto", "Automatic", "Automatisch");
        put("hudsize", "Size of the HUD", "Größe des HUDs");
        put("hudsize.more", "Hotbar, hearts and chat.", "Schnellleiste, Herzen und Chat.");
        put("fps", "FPS limit", "FPS-Grenze");
        put("fps.all", "No limit", "Keine Grenze");
        put("full_rate", "Full FPS when it gets warm", "Volle FPS, wenn es warm wird");
        put("full_rate.more", "iOS slows the screen down to 40 when warm.", "iOS bremst den Bildschirm sonst auf 40.");
        put("resolution", "Resolution", "Auflösung");
        put("resolution.more", "Lower is faster, but less sharp.", "Weniger ist schneller, aber unschärfer.");
        put("distance", "Render distance", "Sichtweite");
        put("simulation", "Simulation distance", "Simulationsweite");
        put("chunks", "%s chunks", "%s Chunks");
        put("vsync", "VSync", "VSync");
        put("performance_hud", "Speed numbers of Metal", "Tempo-Anzeige von Metal");
        put("menus.touch", "Menus for fingers", "Menüs für Finger");
        put("menus.touch.more", "Larger, and lists scroll with one finger.", "Größer, und Listen scrollen mit einem Finger.");
        put("kind.pad", "iPad", "iPad");
        put("kind.phone", "iPhone", "iPhone");
        put("app.controls", "Edit the on-screen controls", "Knöpfe auf dem Bildschirm bearbeiten");
        put("app.settings", "All settings of the app", "Alle Einstellungen der App");
        put("app.clips", "Clips", "Clips");
        put("mouse_speed", "Look speed", "Tempo beim Umsehen");
        put("press_duration", "Hold time to break blocks", "Haltezeit zum Abbauen");
        put("gesture_mouse", "Tap to place, hold to break", "Tippen setzt, Halten baut ab");
        put("gesture_hotbar", "Tap the hotbar", "Schnellleiste antippen");
        put("slideable_hotbar", "Slide along the hotbar", "Über die Schnellleiste wischen");
        put("disable_haptics", "No vibration", "Keine Vibration");
        put("gyroscope_enable", "Look around by turning the device", "Umsehen durch Drehen des Geräts");
        put("gyroscope_sensitivity", "Turning speed", "Tempo beim Drehen");
        put("gyroscope_invert", "Turn the other way round", "Drehen umkehren");
        put("hardware_hide", "Hide controls with a mouse or controller", "Knöpfe mit Maus oder Controller ausblenden");
        put("controller_look", "Controller: look speed", "Controller: Tempo beim Umsehen");
        put("controller_cursor", "Controller: pointer speed", "Controller: Tempo des Zeigers");
        put("controller_invert", "Controller: up is down", "Controller: oben und unten tauschen");
        put("shader.level", "The Crystall shader", "Der Crystall-Shader");
        put("shader.level.more", "Realistic water, soft shadows, real clouds.", "Echtes Wasser, weiche Schatten, echte Wolken.");
        put("level.fast", "Fast", "Schnell");
        put("level.normal", "Normal", "Normal");
        put("level.beautiful", "Beautiful", "Schön");
        put("shader.WATER_WAVES", "Waves", "Wellen");
        put("shader.WATER_CLEAR", "Clear water", "Klares Wasser");
        put("shader.WATER_CAUSTICS", "Light on the ground under water", "Licht auf dem Grund im Wasser");
        put("shader.SHADOWS", "Shadows", "Schatten");
        put("shader.GODRAYS", "Rays of light", "Lichtstrahlen");
        put("shader.CLOUDS", "Clouds", "Wolken");
        put("clouds.flat", "Flat", "Flach");
        put("clouds.deep", "With depth", "Mit Tiefe");
        put("shader.BLOOM", "Bright things glow", "Helles leuchtet");
        put("shader.WAVING_PLANTS", "Plants in the wind", "Pflanzen im Wind");
        put("shader.WAVING_LEAVES", "Leaves in the wind", "Blätter im Wind");
        put("shader.BRIGHTNESS", "Brightness", "Helligkeit");
        put("shader.SATURATION", "Colors", "Farben");
        put("shader.FOG", "Haze in the distance", "Dunst in der Ferne");
        put("shader.others", "Other shader packs", "Andere Shaderpacks");
        put("shader.none", "Shaders need the mod Iris.", "Für Shader braucht es die Mod Iris.");
        put("shader.none.app", "Choose the renderer Crystall Metal in the app, in the settings of this profile. Then the Crystall shader is here.", "Wähle in der App in den Einstellungen dieses Profils den Renderer Crystall Metal. Dann ist der Crystall-Shader hier.");
        put("keys.edit", "Change keys", "Tasten ändern");
        put("bar.close", "Close", "Schließen");
        put("bar.take", "Tap: take", "Tippen: nehmen");
        put("bar.move", "Tap: move over", "Tippen: verschieben");
        put("bar.half", "Tap: take half", "Tippen: Hälfte nehmen");
        put("bar.throw", "Tap: throw away", "Tippen: wegwerfen");
        put("key.category", "Crystall", "Crystall");
        put("key.zoom", "Zoom", "Zoom");
        put("key.bright", "Full brightness", "Volle Helligkeit");
        put("key.settings", "Crystall settings", "Crystall-Einstellungen");
        put("key.hud", "Arrange the HUD", "HUD anordnen");
    }

    public static String of(String id, Object... values) {
        String[] both = ALL.get(id);
        if (both == null) {
            return id;
        }
        MinecraftClient client = MinecraftClient.getInstance();
        boolean german = client != null && client.options != null && client.options.language != null && client.options.language.startsWith("de");
        String text = both[german ? 1 : 0];
        return values.length == 0 ? text : String.format(text, values);
    }

    public static Text text(String id, Object... values) {
        return Text.literal(of(id, values));
    }

    /** For names Minecraft itself looks up: the keys in its controls menu */
    public static String lookup(String key) {
        if (key.startsWith("crystall.")) {
            return of(key.substring(9));
        }
        return key.equals("key.category.crystall.keys") ? of("key.category") : null;
    }
}
