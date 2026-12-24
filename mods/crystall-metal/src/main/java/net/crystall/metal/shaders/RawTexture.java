package net.crystall.metal.shaders;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.Map;

/**
 * Picture data without a header, as packs bring it for volumes and tables:
 * "file.dat TEXTURE_3D RGB16F 32 64 32 RGB HALF_FLOAT". Metal knows fewer layouts than OpenGL, so it is converted.
 */
public record RawTexture(boolean volume, int format, int width, int height, int depth, int pixel, ByteBuffer data) {
    /** @param formats MTLPixelFormat of the names of OpenGL's formats */
    public static RawTexture read(String[] p, byte[] file, Map<String, Integer> formats) throws IOException {
        int sizes = switch (p[1]) {
            case "TEXTURE_1D" -> 1;
            case "TEXTURE_2D", "TEXTURE_RECTANGLE" -> 2;
            case "TEXTURE_3D" -> 3;
            default -> throw new IOException("Unknown kind " + p[1]);
        };
        Integer format = formats.get(p[2].toUpperCase(java.util.Locale.ROOT));
        if (p.length < 5 + sizes || format == null) {
            throw new IOException("Can't read " + String.join(" ", p));
        }
        int w = Integer.parseInt(p[3]);
        int h = sizes > 1 ? Integer.parseInt(p[4]) : 1;
        int d = sizes > 2 ? Integer.parseInt(p[5]) : 1;
        String layout = p[3 + sizes].toUpperCase(java.util.Locale.ROOT).replace("_INTEGER", "");
        int parts = switch (layout) {
            case "RED" -> 1;
            case "RG" -> 2;
            case "RGB", "BGR" -> 3;
            case "RGBA", "BGRA" -> 4;
            default -> throw new IOException("Unknown layout " + layout);
        };
        Kind from = kind(p[4 + sizes].toUpperCase(java.util.Locale.ROOT));
        Target to = target(format);
        if (from == null || to == null) {
            throw new IOException("Can't convert " + String.join(" ", p));
        }
        long n = (long) w * h * d;
        if (file.length < n * parts * from.bytes) {
            throw new IOException("Too short: " + file.length + " bytes for " + String.join(" ", p));
        }
        ByteBuffer in = ByteBuffer.wrap(file).order(ByteOrder.LITTLE_ENDIAN);
        ByteBuffer out = ByteBuffer.allocate((int) (n * to.parts * to.kind.bytes)).order(ByteOrder.LITTLE_ENDIAN);
        boolean swap = layout.startsWith("BGR");
        double[] v = new double[4];
        for (long k = 0; k < n; k++) {
            v[1] = v[2] = 0;
            v[3] = 1;
            for (int c = 0; c < parts; c++) {
                v[swap && c < 3 ? 2 - c : c] = get(in, from, !to.whole);
            }
            for (int c = 0; c < to.parts; c++) {
                put(out, to, v[c]);
            }
        }
        return new RawTexture(sizes == 3, format, w, h, d, to.parts * to.kind.bytes, out.flip());
    }

    private enum Kind {
        BYTE(1), UNSIGNED_BYTE(1), SHORT(2), UNSIGNED_SHORT(2), INT(4), UNSIGNED_INT(4), HALF_FLOAT(2), FLOAT(4);

        final int bytes;

        Kind(int bytes) {
            this.bytes = bytes;
        }
    }

    private record Target(Kind kind, int parts, boolean whole) {
    }

    private static Kind kind(String name) {
        for (Kind k : Kind.values()) {
            if (k.name().equals(name)) {
                return k;
            }
        }
        return null;
    }

    /** What a pixel of a MTLPixelFormat is made of */
    private static Target target(int f) {
        return switch (f) {
            case 10 -> new Target(Kind.UNSIGNED_BYTE, 1, false);
            case 12 -> new Target(Kind.BYTE, 1, false);
            case 13 -> new Target(Kind.UNSIGNED_BYTE, 1, true);
            case 14 -> new Target(Kind.BYTE, 1, true);
            case 20 -> new Target(Kind.UNSIGNED_SHORT, 1, false);
            case 22 -> new Target(Kind.SHORT, 1, false);
            case 23 -> new Target(Kind.UNSIGNED_SHORT, 1, true);
            case 24 -> new Target(Kind.SHORT, 1, true);
            case 25 -> new Target(Kind.HALF_FLOAT, 1, false);
            case 30 -> new Target(Kind.UNSIGNED_BYTE, 2, false);
            case 32 -> new Target(Kind.BYTE, 2, false);
            case 33 -> new Target(Kind.UNSIGNED_BYTE, 2, true);
            case 34 -> new Target(Kind.BYTE, 2, true);
            case 53 -> new Target(Kind.UNSIGNED_INT, 1, true);
            case 54 -> new Target(Kind.INT, 1, true);
            case 55 -> new Target(Kind.FLOAT, 1, false);
            case 60 -> new Target(Kind.UNSIGNED_SHORT, 2, false);
            case 62 -> new Target(Kind.SHORT, 2, false);
            case 63 -> new Target(Kind.UNSIGNED_SHORT, 2, true);
            case 64 -> new Target(Kind.SHORT, 2, true);
            case 65 -> new Target(Kind.HALF_FLOAT, 2, false);
            case 70 -> new Target(Kind.UNSIGNED_BYTE, 4, false);
            case 72 -> new Target(Kind.BYTE, 4, false);
            case 73 -> new Target(Kind.UNSIGNED_BYTE, 4, true);
            case 74 -> new Target(Kind.BYTE, 4, true);
            case 103 -> new Target(Kind.UNSIGNED_INT, 2, true);
            case 104 -> new Target(Kind.INT, 2, true);
            case 105 -> new Target(Kind.FLOAT, 2, false);
            case 110 -> new Target(Kind.UNSIGNED_SHORT, 4, false);
            case 112 -> new Target(Kind.SHORT, 4, false);
            case 113 -> new Target(Kind.UNSIGNED_SHORT, 4, true);
            case 114 -> new Target(Kind.SHORT, 4, true);
            case 115 -> new Target(Kind.HALF_FLOAT, 4, false);
            case 123 -> new Target(Kind.UNSIGNED_INT, 4, true);
            case 124 -> new Target(Kind.INT, 4, true);
            case 125 -> new Target(Kind.FLOAT, 4, false);
            default -> null;
        };
    }

    private static double get(ByteBuffer b, Kind k, boolean fraction) {
        return switch (k) {
            case BYTE -> fraction ? Math.max(-1, b.get() / 127.0) : b.get();
            case UNSIGNED_BYTE -> (b.get() & 0xFF) / (fraction ? 255.0 : 1.0);
            case SHORT -> fraction ? Math.max(-1, b.getShort() / 32767.0) : b.getShort();
            case UNSIGNED_SHORT -> (b.getShort() & 0xFFFF) / (fraction ? 65535.0 : 1.0);
            case INT -> fraction ? Math.max(-1, b.getInt() / 2147483647.0) : b.getInt();
            case UNSIGNED_INT -> (b.getInt() & 0xFFFFFFFFL) / (fraction ? 4294967295.0 : 1.0);
            case HALF_FLOAT -> Float.float16ToFloat(b.getShort());
            case FLOAT -> b.getFloat();
        };
    }

    private static void put(ByteBuffer b, Target t, double v) {
        boolean f = !t.whole;
        switch (t.kind) {
            case BYTE -> b.put((byte) Math.round(f ? Math.clamp(v, -1, 1) * 127 : v));
            case UNSIGNED_BYTE -> b.put((byte) Math.round(f ? Math.clamp(v, 0, 1) * 255 : v));
            case SHORT -> b.putShort((short) Math.round(f ? Math.clamp(v, -1, 1) * 32767 : v));
            case UNSIGNED_SHORT -> b.putShort((short) Math.round(f ? Math.clamp(v, 0, 1) * 65535 : v));
            case INT, UNSIGNED_INT -> b.putInt((int) (long) v);
            case HALF_FLOAT -> b.putShort(Float.floatToFloat16((float) v));
            case FLOAT -> b.putFloat((float) v);
        }
    }
}
