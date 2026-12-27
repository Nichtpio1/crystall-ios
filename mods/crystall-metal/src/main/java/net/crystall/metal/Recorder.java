package net.crystall.metal;

import it.unimi.dsi.fastutil.objects.Object2IntOpenHashMap;
import java.util.ArrayDeque;
import org.lwjgl.system.MemoryUtil;

/**
 * Writes what Minecraft wants to draw into plain memory. The native drawing thread reads it, so no
 * call on the game thread ever waits for the graphics driver.
 */
final class Recorder {
    static final int BEGIN = 1, END = 2, PIPELINE = 3, UNIFORM = 4, TEXTURE = 5, SCISSOR = 6, VERTICES = 7, INDICES = 8, DRAW_INDEXED = 9, DRAW = 10,
        CLEAR = 11, WRITE_BUFFER = 12, COPY_BUFFER = 13, WRITE_TEXTURE = 14, TEXTURE_TO_BUFFER = 15, TEXTURE_TO_TEXTURE = 16, PRESENT = 17, DELETE = 18,
        COMMIT = 19, BEGIN_MULTI = 20, MIPS = 21, CLEAR_FLOAT = 22,
        BEGIN_PASS = 23, VERTICES_AT = 24, DRAW_INDEXED_FULL = 25, DRAW_FULL = 26, DRAW_INDEXED_INDIRECT = 27, DRAW_INDIRECT = 28, PUSH = 29, CLEAR_AREA = 30, VIEWPORT = 31, DISPATCH = 32, UPSCALE = 33;
    static final int BUFFER = 1, TEXTURE_KIND = 2, VIEW = 3, SAMPLER = 4, PIPELINE_KIND = 5;

    /** Frames the game may be ahead of the graphics chip. */
    private static final int AHEAD = 2;
    private static final int STAGING_SIZE = 4 << 20;
    private static final int BLOCK = CM.blockSize();

    private static long block = CM.submit(0, 0);
    private static long pos = block;
    private static long end = block + BLOCK;
    /** The frame being recorded. */
    private static long serial = 1;

    private static final Object2IntOpenHashMap<String> NAMES = new Object2IntOpenHashMap<>();

    static {
        NAMES.defaultReturnValue(-1);
    }

    private Recorder() {
    }

    static int name(String name) {
        int id = NAMES.getInt(name);
        if (id < 0) {
            id = CM.name(name);
            NAMES.put(name, id);
        }
        return id;
    }

    static void op(int op, int a, int more) {
        if (pos + 8 + more > end) {
            flush();
        }
        MemoryUtil.memPutInt(pos, op);
        MemoryUtil.memPutInt(pos + 4, a);
        pos += 8;
    }

    static void i(int v) {
        MemoryUtil.memPutInt(pos, v);
        pos += 4;
    }

    static void f(float v) {
        MemoryUtil.memPutFloat(pos, v);
        pos += 4;
    }

    static void l(long v) {
        MemoryUtil.memPutLong(pos, v);
        pos += 8;
    }

    static void d(double v) {
        MemoryUtil.memPutDouble(pos, v);
        pos += 8;
    }

    static void flush() {
        block = CM.submit(block, (int) (pos - block));
        pos = block;
        end = block + BLOCK;
    }

    /** Lets the drawing thread start early on long frames. */
    static void passEnded() {
        op(END, 0, 0);
        if (pos - block > BLOCK / 8) {
            flush();
        }
    }

    static void delete(int kind, long pointer) {
        op(DELETE, kind, 8);
        l(pointer);
    }

    static long serial() {
        return serial;
    }

    static void commit() {
        op(COMMIT, 0, 8);
        l(serial);
        flush();
        serial++;
    }

    static void endFrame() {
        commit();
        CM.await(serial - 1 - AHEAD, Long.MAX_VALUE);
    }

    static boolean await(long wanted, long nanos) {
        if (CM.done() >= wanted) {
            return true;
        }
        if (nanos == 0) {
            return false;
        }
        if (nanos < 0) {
            // Minecraft says "forever" with -1
            nanos = Long.MAX_VALUE;
        }
        if (wanted >= serial) {
            commit();
        }
        return CM.await(wanted, nanos);
    }

    static void finish() {
        commit();
        CM.await(serial - 1, 2_000_000_000L);
    }

    // Memory for data on its way to buffers and textures

    private record Staging(long buffer, long address, long serial) {
    }

    private static final ArrayDeque<Staging> USED = new ArrayDeque<>();
    private static Staging staging;
    private static int stagingPos;
    static long upBuffer, upOffset, upAddress;

    static void upload(long size) {
        if (size > STAGING_SIZE / 2) {
            upBuffer = buffer(size, 0);
            upAddress = CM.contents(upBuffer);
            upOffset = 0;
            bigUpload = true;
            return;
        }
        if (staging == null || stagingPos + size > STAGING_SIZE) {
            if (staging != null) {
                USED.add(new Staging(staging.buffer, staging.address, serial));
            }
            Staging old = USED.peek();
            if (old != null && CM.done() >= old.serial) {
                staging = USED.poll();
            } else {
                long b = buffer(STAGING_SIZE, 0);
                staging = new Staging(b, CM.contents(b), 0);
            }
            stagingPos = 0;
        }
        upBuffer = staging.buffer;
        upOffset = stagingPos;
        upAddress = staging.address + stagingPos;
        stagingPos += (int) (size + 15 & ~15L);
    }

    private static boolean bigUpload;

    static void uploaded() {
        if (bigUpload) {
            bigUpload = false;
            delete(BUFFER, upBuffer);
        }
    }

    static long buffer(long size, int usage) {
        long b = CM.newBuffer(size, usage);
        if (b == 0) {
            throw new net.minecraft.client.util.TextureAllocationException("Could not allocate buffer of " + size);
        }
        return b;
    }
}
