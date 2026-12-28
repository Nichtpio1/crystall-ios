package net.crystall.mod;

import java.util.HashMap;
import java.util.Map;
import net.minecraft.client.MinecraftClient;
import net.minecraft.text.Text;

/** Everything the mod says, in English, German and Arabic */
public final class Words {
    private static final Map<String, String[]> ALL = new HashMap<>();

    private Words() {
    }

    private static void put(String id, String en, String de, String ar) {
        ALL.put(id, new String[] {en, de, ar});
    }

    static {
        put("on", "On", "An", "تشغيل");
        put("off", "Off", "Aus", "إيقاف");
        put("continue", "Continue", "Weiterspielen", "متابعة اللعب");
        put("mods", "Mods", "Mods", "المودات");
        put("shaders", "Shaders", "Shader", "الشيدر");
        put("hud", "HUD", "HUD", "HUD");
        put("settings", "Crystall", "Crystall", "Crystall");
        put("back", "Back", "Zurück", "رجوع");
        put("done", "Done", "Fertig", "تم");
        put("reset", "Reset", "Zurücksetzen", "إعادة الضبط");
        put("look", "Look", "Aussehen", "المظهر");
        put("play", "Playing", "Spielen", "اللعب");
        put("keys", "Keys", "Tasten", "المفاتيح");
        put("menus", "New start and pause menus", "Neues Start- und Pausemenü", "قائمتا بدء وإيقاف مؤقت جديدتان");
        put("menus.more", "Your last world or server is one tap away.", "Deine letzte Welt oder dein letzter Server ist einen Tipp entfernt.", "آخر عالم أو خادم لعبت فيه على بعد ضغطة.");
        put("widgets", "New buttons everywhere", "Neue Knöpfe überall", "أزرار جديدة في كل مكان");
        put("widgets.more", "Buttons, sliders, text fields, tabs and tooltips in all menus.", "Knöpfe, Regler, Textfelder, Reiter und Infotexte in allen Menüs.", "الأزرار وأشرطة التمرير وحقول النص والتبويبات والتلميحات في كل القوائم.");
        put("containers", "Dark inventories", "Dunkle Inventare", "مخزون داكن");
        put("containers.more", "Chests, crafting table, furnace and all the others.", "Truhen, Werkbank, Ofen und alle anderen.", "الصناديق وطاولة الصنع والفرن وكل ما شابهها.");
        put("hotbar", "New hotbar", "Neue Schnellleiste", "شريط عناصر جديد");
        put("hotbar.more", "With a slim experience bar.", "Mit schmaler Erfahrungsleiste.", "مع شريط خبرة رفيع.");
        put("stamps", "Time in the chat", "Uhrzeit im Chat", "الوقت في الدردشة");
        put("stamps.more", "Shows when each message came.", "Zeigt, wann jede Nachricht kam.", "يعرض وقت وصول كل رسالة.");
        put("shulker", "Look into shulker boxes", "In Shulkerkisten schauen", "النظر داخل صناديق الشولكر");
        put("shulker.more", "Their items show up in the tooltip.", "Der Inhalt steht im Infotext.", "تظهر محتوياتها في التلميح.");
        put("bright", "Full brightness", "Volle Helligkeit", "إضاءة كاملة");
        put("bright.more", "Caves and nights without darkness.", "Höhlen und Nächte ohne Dunkelheit.", "كهوف وليال بلا ظلام.");
        put("sprint", "Always sprint", "Immer sprinten", "ركض دائم");
        put("sprint.more", "Walking forward is enough.", "Vorwärts laufen reicht.", "يكفي أن تمشي إلى الأمام.");
        put("fire", "Lower fire", "Niedrigeres Feuer", "نار أخفض");
        put("fire.more", "You see more while you burn.", "Du siehst mehr, während du brennst.", "ترى أكثر وأنت تحترق.");
        put("death", "Place of death", "Todesort", "مكان الموت");
        put("death.more", "The death screen shows the coordinates.", "Der Todesbildschirm zeigt die Koordinaten.", "تعرض شاشة الموت الإحداثيات.");
        put("keys.hint", "Change them under Options, Controls. Playing by touch: add a button with the key to your touch controls.", "Ändern unter Optionen, Steuerung. Beim Spielen mit den Fingern: Leg dir in der Touch-Steuerung einen Knopf mit der Taste an.", "غيرها من الخيارات، ثم التحكم. إذا كنت تلعب باللمس فأضف زرا بهذا المفتاح إلى أزرار اللمس.");
        put("key.none", "not set", "nicht belegt", "غير محدد");
        put("died", "You died at %s", "Gestorben bei %s", "مت عند %s");
        put("hud.hint", "Drag to move, tap to switch on or off", "Ziehen zum Verschieben, Tippen für an oder aus", "اسحب للتحريك، واضغط للتشغيل أو الإيقاف");
        put("hud.edit", "Arrange the HUD", "HUD anordnen", "ترتيب الـ HUD");
        put("hud.fps", "Frames per second", "Bilder pro Sekunde", "الإطارات في الثانية");
        put("hud.place", "Position", "Position", "الموقع");
        put("hud.time", "Day and time", "Tag und Uhrzeit", "اليوم والوقت");
        put("hud.ping", "Ping", "Ping", "زمن الاستجابة");
        put("hud.armor", "Armor and tool", "Rüstung und Werkzeug", "الدرع والأداة");
        put("hud.effects", "Effects", "Effekte", "التأثيرات");
        put("hud.keys", "Pressed keys", "Gedrückte Tasten", "المفاتيح المضغوطة");
        put("day", "Day %s", "Tag %s", "اليوم %s");
        put("server", "Server", "Server", "خادم");
        put("world", "World", "Welt", "عالم");
        put("now", "just now", "gerade eben", "الآن");
        put("minutes", "%s min ago", "vor %s min", "قبل %s د");
        put("hours", "%s h ago", "vor %s h", "قبل %s س");
        put("yesterday", "yesterday", "gestern", "أمس");
        put("days", "%s days ago", "vor %s Tagen", "قبل %s أيام");
        put("nothing", "Nothing played yet", "Noch nichts gespielt", "لم تلعب شيئا بعد");
        put("speed", "Speed", "Tempo", "السرعة");
        put("touch", "Touch", "Touch", "اللمس");
        put("shader", "Shader", "Shader", "الشيدر");
        put("auto", "Automatic", "Automatisch", "تلقائي");
        put("hudsize", "Size of the HUD", "Größe des HUDs", "حجم الـ HUD");
        put("hudsize.more", "Hotbar, hearts and chat.", "Schnellleiste, Herzen und Chat.", "شريط العناصر والقلوب والدردشة.");
        put("fps", "FPS limit", "FPS-Grenze", "حد الإطارات");
        put("fps.all", "No limit", "Keine Grenze", "بلا حد");
        put("free_fps", "No FPS limit from the screen", "Keine FPS-Grenze durch den Bildschirm", "بلا حد للإطارات من الشاشة");
        put("free_fps.more", "Can go over 60, but the screen shows no more.", "Kann über 60 gehen, der Bildschirm zeigt aber nicht mehr.", "يمكن أن تتجاوز 60، لكن الشاشة لا تعرض أكثر.");
        put("full_rate", "Full FPS when it gets warm", "Volle FPS, wenn es warm wird", "إطارات كاملة عند السخونة");
        put("full_rate.more", "iOS slows the screen down to 40 when warm.", "iOS bremst den Bildschirm sonst auf 40.", "يبطئ iOS الشاشة إلى 40 عندما يسخن الجهاز.");
        put("resolution", "Resolution", "Auflösung", "الدقة");
        put("resolution.more", "Lower is faster, but less sharp.", "Weniger ist schneller, aber unschärfer.", "الأقل أسرع لكنه أقل وضوحا.");
        put("fast.world", "Faster world", "Schnellere Welt", "عالم أسرع");
        put("fast.world.more", "Leaves out what you cannot see.", "Lässt weg, was man nicht sieht.", "يتجاهل ما لا يمكنك رؤيته.");
        put("fast.scale", "Upscaling", "Hochskalieren", "رفع الدقة");
        put("fast.scale.more", "Draws the world smaller and enlarges it. Menus stay sharp. With shaders this helps the most.", "Zeichnet die Welt kleiner und vergrößert sie. Menüs bleiben scharf. Mit Shadern bringt das am meisten.", "يرسم العالم أصغر ثم يكبّره. تبقى القوائم واضحة. هذا أكثر ما يفيد مع المظللات.");
        put("distance", "Render distance", "Sichtweite", "مسافة الرؤية");
        put("simulation", "Simulation distance", "Simulationsweite", "مسافة المحاكاة");
        put("chunks", "%s chunks", "%s Chunks", "%s تشنك");
        put("vsync", "VSync", "VSync", "VSync");
        put("performance_hud", "Speed numbers of Metal", "Tempo-Anzeige von Metal", "أرقام سرعة Metal");
        put("menus.touch", "Menus for fingers", "Menüs für Finger", "قوائم للأصابع");
        put("menus.touch.more", "Larger, and lists scroll with one finger.", "Größer, und Listen scrollen mit einem Finger.", "أكبر، وتمرر القوائم بإصبع واحد.");
        put("kind.pad", "iPad", "iPad", "iPad");
        put("kind.phone", "iPhone", "iPhone", "iPhone");
        put("app.controls", "Edit the on-screen controls", "Knöpfe auf dem Bildschirm bearbeiten", "تعديل الأزرار على الشاشة");
        put("app.settings", "All settings of the app", "Alle Einstellungen der App", "كل إعدادات التطبيق");
        put("app.clips", "Clips", "Clips", "المقاطع");
        put("mouse_speed", "Look speed", "Tempo beim Umsehen", "سرعة النظر");
        put("press_duration", "Hold time to break blocks", "Haltezeit zum Abbauen", "مدة الضغط لكسر المكعبات");
        put("gesture_mouse", "Tap to place, hold to break", "Tippen setzt, Halten baut ab", "اضغط للوضع، واستمر للكسر");
        put("gesture_hotbar", "Tap the hotbar", "Schnellleiste antippen", "الضغط على شريط العناصر");
        put("slideable_hotbar", "Slide along the hotbar", "Über die Schnellleiste wischen", "السحب على شريط العناصر");
        put("disable_haptics", "No vibration", "Keine Vibration", "بلا اهتزاز");
        put("gyroscope_enable", "Look around by turning the device", "Umsehen durch Drehen des Geräts", "النظر حولك بتدوير الجهاز");
        put("gyroscope_sensitivity", "Turning speed", "Tempo beim Drehen", "سرعة التدوير");
        put("gyroscope_invert", "Turn the other way round", "Drehen umkehren", "عكس اتجاه التدوير");
        put("hardware_hide", "Hide controls with a mouse or controller", "Knöpfe mit Maus oder Controller ausblenden", "إخفاء الأزرار مع الفأرة أو يد التحكم");
        put("controller_look", "Controller: look speed", "Controller: Tempo beim Umsehen", "يد التحكم: سرعة النظر");
        put("controller_cursor", "Controller: pointer speed", "Controller: Tempo des Zeigers", "يد التحكم: سرعة المؤشر");
        put("controller_invert", "Controller: up is down", "Controller: oben und unten tauschen", "يد التحكم: عكس الأعلى والأسفل");
        put("shader.level", "The Crystall shader", "Der Crystall-Shader", "شيدر Crystall");
        put("shader.level.more", "Realistic water, soft shadows, real clouds.", "Echtes Wasser, weiche Schatten, echte Wolken.", "ماء واقعي وظلال ناعمة وسحب حقيقية.");
        put("level.fast", "Fast", "Schnell", "سريع");
        put("level.normal", "Normal", "Normal", "عادي");
        put("level.beautiful", "Beautiful", "Schön", "جميل");
        put("shader.WATER_WAVES", "Waves", "Wellen", "الأمواج");
        put("shader.WATER_CLEAR", "Clear water", "Klares Wasser", "ماء صاف");
        put("shader.WATER_CAUSTICS", "Light on the ground under water", "Licht auf dem Grund im Wasser", "الضوء على القاع تحت الماء");
        put("shader.SHADOWS", "Shadows", "Schatten", "الظلال");
        put("shader.GODRAYS", "Rays of light", "Lichtstrahlen", "أشعة الضوء");
        put("shader.CLOUDS", "Clouds", "Wolken", "السحب");
        put("clouds.flat", "Flat", "Flach", "مسطحة");
        put("clouds.deep", "With depth", "Mit Tiefe", "بعمق");
        put("shader.BLOOM", "Bright things glow", "Helles leuchtet", "توهج الأشياء المضيئة");
        put("shader.WAVING_PLANTS", "Plants in the wind", "Pflanzen im Wind", "النباتات في الريح");
        put("shader.WAVING_LEAVES", "Leaves in the wind", "Blätter im Wind", "الأوراق في الريح");
        put("shader.BRIGHTNESS", "Brightness", "Helligkeit", "السطوع");
        put("shader.SATURATION", "Colors", "Farben", "الألوان");
        put("shader.FOG", "Haze in the distance", "Dunst in der Ferne", "ضباب في البعيد");
        put("shader.others", "Other shader packs", "Andere Shaderpacks", "حزم شيدر أخرى");
        put("shader.none", "Shaders need the mod Iris.", "Für Shader braucht es die Mod Iris.", "يحتاج الشيدر إلى المود Iris.");
        put("shader.none.app", "Choose the renderer Crystall Metal in the app, in the settings of this profile. Then the Crystall shader is here.", "Wähle in der App in den Einstellungen dieses Profils den Renderer Crystall Metal. Dann ist der Crystall-Shader hier.", "اختر محرك الرسم Crystall Metal في التطبيق من إعدادات هذا الملف الشخصي، وسيظهر شيدر Crystall هنا.");
        put("keys.edit", "Change keys", "Tasten ändern", "تغيير المفاتيح");
        put("bar.close", "Close", "Schließen", "إغلاق");
        put("bar.take", "Tap: take", "Tippen: nehmen", "الضغط: أخذ");
        put("bar.move", "Tap: move over", "Tippen: verschieben", "الضغط: نقل");
        put("bar.half", "Tap: take half", "Tippen: Hälfte nehmen", "الضغط: أخذ النصف");
        put("bar.throw", "Tap: throw away", "Tippen: wegwerfen", "الضغط: رمي");
        put("key.category", "Crystall", "Crystall", "Crystall");
        put("key.zoom", "Zoom", "Zoom", "تقريب");
        put("key.bright", "Full brightness", "Volle Helligkeit", "إضاءة كاملة");
        put("key.settings", "Crystall settings", "Crystall-Einstellungen", "إعدادات Crystall");
        put("key.hud", "Arrange the HUD", "HUD anordnen", "ترتيب الـ HUD");
    }

    public static String of(String id, Object... values) {
        String[] all = ALL.get(id);
        if (all == null) {
            return id;
        }
        MinecraftClient client = MinecraftClient.getInstance();
        String language = client != null && client.options != null && client.options.language != null ? client.options.language : "";
        String text = all[language.startsWith("de") ? 1 : language.startsWith("ar") ? 2 : 0];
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
