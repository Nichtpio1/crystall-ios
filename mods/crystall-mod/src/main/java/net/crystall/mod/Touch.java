package net.crystall.mod;

import java.util.List;
import net.crystall.mod.gui.HudScreen;
import net.crystall.mod.gui.IconButton;
import net.crystall.mod.mixin.HandledScreenAccess;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.Mouse;
import net.minecraft.client.gui.Element;
import net.minecraft.client.gui.ParentElement;
import net.minecraft.client.gui.screen.ChatScreen;
import net.minecraft.client.gui.screen.Screen;
import net.minecraft.client.gui.screen.ingame.AbstractSignEditScreen;
import net.minecraft.client.gui.screen.ingame.BookEditScreen;
import net.minecraft.client.gui.screen.ingame.CreativeInventoryScreen;
import net.minecraft.client.gui.screen.ingame.HandledScreen;
import net.minecraft.client.gui.widget.ClickableWidget;
import net.minecraft.client.gui.widget.EditBoxWidget;
import net.minecraft.client.gui.widget.ScrollableWidget;
import net.minecraft.client.gui.widget.TextFieldWidget;
import net.minecraft.client.input.MouseInput;
import net.minecraft.client.util.Window;
import net.minecraft.screen.slot.Slot;
import net.minecraft.screen.slot.SlotActionType;
import org.jspecify.annotations.Nullable;

/**
 * Menus for fingers. The finger arrives as the left mouse button; here it is found out what it means: a tap, scrolling
 * a list, carrying an item or looking at one. And menus get as large as they can be.
 */
public final class Touch {
    public enum Kind { OFF, PAD, PHONE }

    /** What a tap on an item does */
    public enum Tap { TAKE, MOVE, HALF, THROW }

    /** A menu that scrolls by itself */
    public interface Scrolls {
        boolean scrollsAt(double x, double y);

        void scrollBy(double pixels);
    }

    private interface Scroller {
        void by(double pixels);
    }

    private enum State {
        NONE,
        /** Minecraft gets everything as it is */
        PASS,
        /** On something that scrolls: tap or scroll? */
        WAIT, SCROLL,
        /** On an item: tap, carry or look? */
        SLOT, CARRY,
        /** Nothing more happens until the finger is lifted */
        DONE
    }

    private static final long HOLD = 420_000_000L;
    public static Tap tap = Tap.TAKE;
    private static State state = State.NONE;
    private static boolean own;
    private static @Nullable Screen screen;
    private static @Nullable Scroller scroller;
    private static @Nullable Slot slot;
    private static double startX, startY, lastY, speed;
    private static long started, lastMoved, lastFrame;
    private static boolean lifted, tapped, keyboard, told;
    private static @Nullable Screen shown;

    private Touch() {
    }

    public static Kind kind() {
        return switch (Config.get("touch", "auto")) {
            case "pad" -> Kind.PAD;
            case "phone" -> Kind.PHONE;
            case "off" -> Kind.OFF;
            default -> !App.there() ? Kind.OFF : App.phone() ? Kind.PHONE : Kind.PAD;
        };
    }

    public static boolean on() {
        return kind() != Kind.OFF;
    }

    /** The size of menus: usual is what the player's own setting gives */
    public static int scale(@Nullable Screen screen, int usual) {
        Kind kind = kind();
        if (kind == Kind.OFF || screen == null || screen instanceof ChatScreen || screen instanceof HudScreen) {
            return usual;
        }
        Window window = MinecraftClient.getInstance().getWindow();
        int wide = window.getFramebufferWidth(), high = window.getFramebufferHeight(), fits;
        if (screen instanceof HandledScreenAccess box) {
            int tall = box.crystall$tall() + (screen instanceof CreativeInventoryScreen ? 56 : 0);
            fits = Math.min(high / (tall + 10), wide / Math.max(340, box.crystall$wide() + 80));
        } else {
            fits = Math.min(high / (kind == Kind.PHONE ? 215 : 265), wide / 320);
        }
        return Math.max(usual, fits);
    }

    /** Before a menu is built, and after the last one is gone */
    public static void fit(MinecraftClient client, @Nullable Screen screen) {
        Window window = client.getWindow();
        int scale = scale(screen, window.calculateScaleFactor(client.options.getGuiScale().getValue(), client.forcesUnicodeFont()));
        if (scale != window.getScaleFactor()) {
            window.setScaleFactor(scale);
        }
    }

    /** What the camera or a round corner takes away: 0 left, 1 top, 2 right, 3 bottom */
    public static int inset(int side) {
        if (!on()) {
            return 0;
        }
        Window window = MinecraftClient.getInstance().getWindow();
        return Math.round(App.inset(side) * (side % 2 == 0 ? window.getScaledWidth() : window.getScaledHeight()));
    }

    /** The buttons beside chests and the inventory */
    public static void bar(HandledScreen<?> screen) {
        if (!on()) {
            return;
        }
        int size = Math.min(26, (screen.height - 20) / 5 - 4), x = inset(0) + 5, y = (screen.height - 5 * (size + 4) + 4) / 2;
        screen.addDrawableChild(new IconButton(x, y, size, IconButton.Icon.CLOSE, "bar.close", () -> false, screen::close));
        IconButton.Icon[] icons = {IconButton.Icon.TAKE, IconButton.Icon.MOVE, IconButton.Icon.HALF, IconButton.Icon.THROW};
        for (Tap each : Tap.values()) {
            y += size + 4;
            screen.addDrawableChild(new IconButton(x, y, size, icons[each.ordinal()], "bar." + each.name().toLowerCase(java.util.Locale.ROOT), () -> tap == each, () -> choose(screen, each)));
        }
    }

    private static void choose(HandledScreen<?> screen, Tap to) {
        if (to == Tap.THROW && !screen.getScreenHandler().getCursorStack().isEmpty()) {
            ((HandledScreenAccess) screen).crystall$click(null, -999, 0, SlotActionType.PICKUP);
            return;
        }
        tap = to;
    }

    // The finger

    /** true: Minecraft must not see this press or release */
    public static boolean button(MinecraftClient client, Mouse mouse, long window, MouseInput input, int action) {
        if (own || input.button() != 0) {
            return false;
        }
        Screen now = client.currentScreen;
        if (action == 1) {
            state = State.NONE;
            if (now == null || client.getOverlay() != null || !on()) {
                return false;
            }
            return down(client, mouse, now);
        }
        State was = state;
        state = State.NONE;
        if (was == State.NONE) {
            return false;
        }
        lifted = true;
        tapped = was == State.WAIT || was == State.PASS;
        if (now == null || now != screen) {
            return was != State.PASS;
        }
        switch (was) {
            case PASS -> {
                return false;
            }
            case WAIT -> press(mouse, window, input, true);
            case SCROLL -> {
                if (System.nanoTime() - lastMoved > 80_000_000L) {
                    speed = 0;
                }
            }
            case SLOT -> tapped(mouse, window, input);
            case CARRY -> {
                Slot to = access().crystall$slotAt(mouse.getScaledX(client.getWindow()), mouse.getScaledY(client.getWindow()));
                if (to != null) {
                    access().crystall$click(to, to.id, 0, SlotActionType.PICKUP);
                }
            }
            default -> {
            }
        }
        return true;
    }

    private static HandledScreenAccess access() {
        return (HandledScreenAccess) screen;
    }

    private static boolean carrying() {
        return screen instanceof HandledScreen<?> box && !box.getScreenHandler().getCursorStack().isEmpty();
    }

    private static boolean down(MinecraftClient client, Mouse mouse, Screen now) {
        double x = mouse.getScaledX(client.getWindow()), y = mouse.getScaledY(client.getWindow());
        screen = now;
        startX = x;
        startY = lastY = y;
        started = lastMoved = System.nanoTime();
        speed = 0;
        lifted = false;
        slot = null;
        state = State.PASS;
        if (now instanceof HandledScreen<?>) {
            slot = access().crystall$slotAt(x, y);
            if (slot != null) {
                state = State.SLOT;
                return true;
            }
            if (carrying() || now instanceof CreativeInventoryScreen creative && creative.isClickInScrollbar(x, y)) {
                return false;
            }
            scroller = steps(now);
            state = State.WAIT;
            return true;
        }
        scroller = find(now, now, x, y);
        if (scroller != null) {
            state = State.WAIT;
            return true;
        }
        near(client, mouse, now, x, y);
        return false;
    }

    private static @Nullable Scroller find(ParentElement in, Screen now, double x, double y) {
        if (in instanceof Scrolls s && s.scrollsAt(x, y)) {
            return s::scrollBy;
        }
        for (Element child : in.children()) {
            if (child instanceof ScrollableWidget list) {
                if (list.visible && list.isMouseOver(x, y) && list.getMaxScrollY() > 0 && x < list.getScrollbarX() - 2) {
                    return by -> list.setScrollY(list.getScrollY() + by);
                }
            } else if (child instanceof ParentElement more && more != now) {
                Scroller found = find(more, now, x, y);
                if (found != null) {
                    return found;
                }
            }
        }
        return null;
    }

    /** For menus that only know the wheel of a mouse */
    private static Scroller steps(Screen now) {
        double x = startX, y = startY;
        double[] rest = new double[1];
        return by -> {
            rest[0] += by;
            for (; Math.abs(rest[0]) >= 18; rest[0] -= Math.copySign(18, rest[0])) {
                now.mouseScrolled(x, y, 0, -Math.signum(rest[0]));
            }
        };
    }

    /** Fingers are not exact: a button right beside the tap counts */
    private static void near(MinecraftClient client, Mouse mouse, Screen now, double x, double y) {
        ClickableWidget best = null;
        double least = 6;
        for (Element child : now.children()) {
            if (child.isMouseOver(x, y)) {
                return;
            }
            if (child instanceof ClickableWidget w && w.visible && w.active) {
                double far = Math.max(Math.max(w.getX() - x, x - w.getRight()), Math.max(w.getY() - y, y - w.getBottom()));
                if (far < least) {
                    least = far;
                    best = w;
                }
            }
        }
        if (best != null) {
            place(client, mouse, Math.clamp(x, best.getX() + 1, best.getRight() - 1), Math.clamp(y, best.getY() + 1, best.getBottom() - 1));
        }
    }

    private static void place(MinecraftClient client, Mouse mouse, double x, double y) {
        Window window = client.getWindow();
        mouse.x = x * window.getWidth() / window.getScaledWidth();
        mouse.y = y * window.getHeight() / window.getScaledHeight();
    }

    /** What was held back, where the finger came down */
    private static void press(Mouse mouse, long window, MouseInput input, boolean release) {
        double x = mouse.x, y = mouse.y;
        own = true;
        try {
            place(MinecraftClient.getInstance(), mouse, startX, startY);
            mouse.onMouseButton(window, input, 1);
            if (release) {
                mouse.onMouseButton(window, input, 0);
            }
        } finally {
            own = false;
            mouse.x = x;
            mouse.y = y;
        }
    }

    private static void tapped(Mouse mouse, long window, MouseInput input) {
        boolean empty = !carrying(), something = slot.hasStack();
        if (tap == Tap.HALF && (something || !empty)) {
            access().crystall$click(slot, slot.id, 1, SlotActionType.PICKUP);
        } else if (tap == Tap.MOVE && empty) {
            if (something) {
                access().crystall$click(slot, slot.id, 0, SlotActionType.QUICK_MOVE);
            }
        } else if (tap == Tap.THROW && empty) {
            if (something) {
                access().crystall$click(slot, slot.id, 1, SlotActionType.THROW);
            }
        } else {
            press(mouse, window, input, true);
        }
    }

    public static void moved(MinecraftClient client, Mouse mouse, long window) {
        if (state == State.NONE || state == State.PASS || state == State.DONE || state == State.CARRY) {
            return;
        }
        if (client.currentScreen != screen) {
            state = State.DONE;
            return;
        }
        double x = mouse.getScaledX(client.getWindow()), y = mouse.getScaledY(client.getWindow());
        double right = Math.abs(x - startX), down = Math.abs(y - startY);
        MouseInput left = new MouseInput(0, 0);
        if (state == State.WAIT) {
            if (down > 4 && down >= right) {
                state = State.SCROLL;
                lastY = y;
            } else if (right > 5) {
                state = State.PASS;
                press(mouse, window, left, false);
            }
        } else if (state == State.SLOT && Math.max(right, down) > 5) {
            if (carrying()) {
                state = State.PASS;
                press(mouse, window, left, false);
            } else if (screen instanceof CreativeInventoryScreen creative && !creative.isInventoryTabSelected() && slot.id < 45 && down >= right) {
                scroller = steps(screen);
                state = State.SCROLL;
                lastY = y;
            } else if (slot.hasStack()) {
                state = State.CARRY;
                press(mouse, window, left, true);
            } else {
                state = State.DONE;
            }
        } else if (state == State.SCROLL && scroller != null) {
            long now = System.nanoTime();
            double by = lastY - y, seconds = Math.max(0.004, (now - lastMoved) / 1e9);
            scroller.by(by);
            speed += (by / seconds - speed) * 0.5;
            lastMoved = now;
            lastY = y;
        }
    }

    /** With every picture */
    public static void frame(MinecraftClient client, Mouse mouse) {
        long now = System.nanoTime();
        double seconds = Math.min(0.1, (now - lastFrame) / 1e9);
        lastFrame = now;
        if (state == State.SLOT && now - started > HOLD && client.currentScreen == screen) {
            // Nothing on the finger: look at the item, its text is shown. Otherwise put one of them down
            state = State.DONE;
            if (carrying()) {
                access().crystall$click(slot, slot.id, 1, SlotActionType.PICKUP);
            }
        }
        if (lifted) {
            lifted = false;
            if (client.currentScreen == screen && !carrying() && on()) {
                place(client, mouse, -1000, -1000); // Nothing stays lit where no finger is
            }
            if (tapped) {
                keyboard(writing(client.currentScreen));
            }
        }
        if (state == State.NONE && speed != 0 && scroller != null) {
            if (client.currentScreen != screen || Math.abs(speed) < 12) {
                speed = 0;
            } else {
                scroller.by(speed * seconds);
                speed *= Math.exp(-3.2 * seconds);
            }
        }
    }

    // The keyboard

    private static boolean always(@Nullable Screen screen) {
        return screen instanceof ChatScreen || screen instanceof AbstractSignEditScreen || screen instanceof BookEditScreen;
    }

    private static boolean writing(@Nullable Screen screen) {
        if (always(screen)) {
            return true;
        }
        Element at = screen;
        for (int deep = 0; at instanceof ParentElement parent && deep < 8; deep++) {
            at = parent.getFocused();
        }
        return at instanceof TextFieldWidget || at instanceof EditBoxWidget;
    }

    private static void keyboard(boolean to) {
        if (to || keyboard) {
            keyboard = to;
            App.keyboard(to);
        }
    }

    static void tick(MinecraftClient client) {
        if (!App.there()) {
            return;
        }
        if (told != on()) {
            told = !told;
            App.touch(told);
        }
        if (shown != client.currentScreen) {
            shown = client.currentScreen;
            if (told) {
                keyboard(always(shown));
            }
        }
    }

    /** For the test */
    public static String state() {
        return state + " " + List.of(Math.round(startX), Math.round(startY));
    }
}
