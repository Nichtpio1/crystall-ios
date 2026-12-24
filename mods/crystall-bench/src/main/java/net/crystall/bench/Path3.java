package net.crystall.bench;

import net.minecraft.world.Heightmap;
import net.minecraft.world.World;

/** The round trip: always the same way over the same land, a few blocks above it. */
final class Path3 {
    private static final int POINTS = 96;
    private final double[] height = new double[POINTS];

    Path3(World world) {
        double[] land = new double[POINTS];
        for (int i = 0; i < POINTS; i++) {
            double a = 2 * Math.PI * i / POINTS;
            double top = 0;
            for (int dx = -8; dx <= 8; dx += 8) {
                for (int dz = -8; dz <= 8; dz += 8) {
                    top = Math.max(top, world.getTopY(Heightmap.Type.MOTION_BLOCKING, (int) x(a) + dx, (int) z(a) + dz));
                }
            }
            land[i] = top;
        }
        // Over the highest place nearby, and evened out: no sudden climbs
        double[] near = new double[POINTS];
        for (int i = 0; i < POINTS; i++) {
            for (int d = -5; d <= 5; d++) {
                near[i] = Math.max(near[i], land[Math.floorMod(i + d, POINTS)]);
            }
        }
        for (int i = 0; i < POINTS; i++) {
            double sum = 0;
            for (int d = -4; d <= 4; d++) {
                sum += near[Math.floorMod(i + d, POINTS)];
            }
            this.height[i] = sum / 9 + 7;
        }
    }

    private static double radius(double a) {
        return 66 + 20 * Math.sin(3 * a);
    }

    static double x(double a) {
        return radius(a) * Math.cos(a);
    }

    static double z(double a) {
        return radius(a) * Math.sin(a);
    }

    double y(double a) {
        double p = a / (2 * Math.PI) * POINTS;
        int i = (int) Math.floor(p);
        double f = p - i;
        f = f * f * (3 - 2 * f);
        return this.height[Math.floorMod(i, POINTS)] * (1 - f) + this.height[Math.floorMod(i + 1, POINTS)] * f;
    }

    /** Along the way, looking a little around. */
    static float yaw(double a) {
        double d = 0.12;
        double way = Math.atan2(z(a + d) - z(a - d), x(a + d) - x(a - d));
        return (float) (Math.toDegrees(way) - 90 + 24 * Math.sin(2 * a));
    }

    static float pitch(double a) {
        return (float) (14 + 9 * Math.sin(3 * a + 1));
    }
}
