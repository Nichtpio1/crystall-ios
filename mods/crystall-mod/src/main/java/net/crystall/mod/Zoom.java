package net.crystall.mod;

import net.minecraft.client.MinecraftClient;

/** Holding the key brings things closer; the wheel says how much. */
public final class Zoom {
    private static float wanted = 4;
    private static float now = 1;
    private static long last;

    private Zoom() {
    }

    private static boolean held() {
        MinecraftClient client = MinecraftClient.getInstance();
        return client.currentScreen == null && Crystall.ZOOM.isPressed();
    }

    /** By how much the field of view is divided in this frame */
    public static float factor() {
        long time = System.nanoTime();
        float seconds = Math.min(0.1F, (time - last) / 1e9F);
        last = time;
        boolean held = held();
        float to = held ? wanted : 1;
        now += (to - now) * (1 - (float) Math.exp(-seconds * 16));
        if (Math.abs(now - to) < 0.01F) {
            now = to;
        }
        if (!held && now == 1) {
            wanted = 4;
        }
        return now;
    }

    public static double slower(double turn) {
        return turn / now;
    }

    public static boolean scroll(double by) {
        if (!held() || by == 0) {
            return false;
        }
        wanted = Math.clamp(wanted * (by > 0 ? 1.25F : 0.8F), 1.5F, 40);
        return true;
    }
}
