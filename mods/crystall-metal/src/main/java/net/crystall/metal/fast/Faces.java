package net.crystall.metal.fast;

import com.mojang.blaze3d.vertex.VertexFormat;
import java.nio.ByteBuffer;
import net.minecraft.client.render.BuiltBuffer;
import net.minecraft.client.render.VertexFormats;
import org.joml.Vector3f;
import org.jspecify.annotations.Nullable;
import org.lwjgl.system.MemoryUtil;

/**
 * The squares of one piece of the world, sorted by where they face. A square that faces away from the camera is never
 * seen: from one side of a piece about half of them are not even handed to the graphics chip.
 */
public final class Faces {
    private static final int SQUARE = 4 * 32;
    /** In this order the visible ones are mostly next to each other */
    private static final int ANY = 0, UP = 1, WEST = 2, NORTH = 3, EAST = 4, SOUTH = 5, DOWN = 6, ALL = 7;
    /** Walking shakes the view a little, and shader packs move leaves in the wind */
    private static final float ROOM = 0.5F;
    /** Fewer squares than this in between are drawn as well, that is cheaper than one more call */
    private static final int GAP = 24;

    private final int[] start;
    /** From where on the squares of a side can be seen, in blocks from the corner of the piece */
    private final float[] edge;

    private Faces(int[] start, float[] edge) {
        this.start = start;
        this.edge = edge;
    }

    /** Objects of Minecraft that keep the order of their squares */
    public interface Holder {
        @Nullable Faces crystall$faces();

        void crystall$faces(@Nullable Faces faces);
    }

    public static @Nullable Faces sort(BuiltBuffer built) {
        BuiltBuffer.DrawParameters p = built.getDrawParameters();
        if (p.mode() != VertexFormat.DrawMode.QUADS || p.format() != VertexFormats.POSITION_COLOR_TEXTURE_LIGHT_NORMAL || p.format().getVertexSize() * 4 != SQUARE) {
            return null;
        }
        ByteBuffer data = built.getBuffer();
        int n = p.vertexCount() / 4;
        if (n < 2 || data.remaining() != n * SQUARE) {
            return null;
        }
        long from = MemoryUtil.memAddress(data);
        byte[] side = new byte[n];
        int[] start = new int[ALL + 1];
        float[] edge = {0, Float.MAX_VALUE, -Float.MAX_VALUE, -Float.MAX_VALUE, Float.MAX_VALUE, Float.MAX_VALUE, -Float.MAX_VALUE};
        boolean sorted = true;
        for (int i = 0; i < n; i++) {
            long a = from + (long) i * SQUARE;
            float x = f(a), y = f(a + 4), z = f(a + 8);
            float ux = f(a + 64) - x, uy = f(a + 68) - y, uz = f(a + 72) - z;
            float vx = f(a + 96) - f(a + 32), vy = f(a + 100) - f(a + 36), vz = f(a + 104) - f(a + 40);
            float nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx;
            float ax = Math.abs(nx), ay = Math.abs(ny), az = Math.abs(nz), little = (ax + ay + az) * 1e-4F;
            int s = ANY;
            if (ay <= little && az <= little && ax > little) {
                s = nx > 0 ? EAST : WEST;
                edge[s] = nx > 0 ? Math.min(edge[s], x) : Math.max(edge[s], x);
            } else if (ax <= little && az <= little && ay > little) {
                s = ny > 0 ? UP : DOWN;
                edge[s] = ny > 0 ? Math.min(edge[s], y) : Math.max(edge[s], y);
            } else if (ax <= little && ay <= little && az > little) {
                s = nz > 0 ? SOUTH : NORTH;
                edge[s] = nz > 0 ? Math.min(edge[s], z) : Math.max(edge[s], z);
            }
            side[i] = (byte) s;
            sorted &= i == 0 || side[i - 1] <= s;
            start[s + 1]++;
        }
        for (int s = 0; s < ALL; s++) {
            start[s + 1] += start[s];
        }
        if (!sorted) {
            // Within one side the order stays: the edge of grass lies on the block's side and has to come after it
            long copy = MemoryUtil.nmemAlloc((long) n * SQUARE);
            if (copy == 0) {
                return null;
            }
            MemoryUtil.memCopy(from, copy, (long) n * SQUARE);
            int[] at = start.clone();
            for (int i = 0; i < n; i++) {
                MemoryUtil.memCopy(copy + (long) i * SQUARE, from + (long) at[side[i]]++ * SQUARE, SQUARE);
            }
            MemoryUtil.nmemFree(copy);
        }
        return new Faces(start, edge);
    }

    private static float f(long at) {
        return MemoryUtil.memGetFloat(at);
    }

    /** Which sides can be seen from here (measured from the corner of the piece), one bit each */
    public int seen(double x, double y, double z) {
        return 1 << ANY | (y > this.edge[UP] - ROOM ? 1 << UP : 0) | (y < this.edge[DOWN] + ROOM ? 1 << DOWN : 0)
            | (x < this.edge[WEST] + ROOM ? 1 << WEST : 0) | (x > this.edge[EAST] - ROOM ? 1 << EAST : 0)
            | (z < this.edge[NORTH] + ROOM ? 1 << NORTH : 0) | (z > this.edge[SOUTH] - ROOM ? 1 << SOUTH : 0);
    }

    /** Which sides the light of a far away sun falls on */
    public static int lit(Vector3f toSun) {
        float x = toSun.x, y = toSun.y, z = toSun.z;
        return 1 << ANY | (y > -0.01 ? 1 << UP : 0) | (y < 0.01 ? 1 << DOWN : 0) | (x < 0.01 ? 1 << WEST : 0) | (x > -0.01 ? 1 << EAST : 0)
            | (z < 0.01 ? 1 << NORTH : 0) | (z > -0.01 ? 1 << SOUTH : 0);
    }

    public interface Draw {
        void squares(int first, int count);
    }

    public void draw(int sides, Draw draw) {
        int from = -1, to = 0;
        for (int s = 0; s < ALL; s++) {
            int a = this.start[s], b = this.start[s + 1];
            if (a == b || (sides >> s & 1) == 0) {
                continue;
            }
            if (from >= 0 && a - to > GAP) {
                draw.squares(from, to - from);
                from = a;
            } else if (from < 0) {
                from = a;
            }
            to = b;
        }
        if (from >= 0) {
            draw.squares(from, to - from);
        }
    }
}
