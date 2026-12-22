package net.crystall.metal;

import mc.BlendFactor;
import mc.BlendOp;
import mc.CompareOp;
import mc.GpuFormat;
import mc.PrimitiveTopology;

/** Minecraft's names in the numbers of Metal */
final class Formats {
    private Formats() {
    }

    /** MTLPixelFormat */
    static int pixel(GpuFormat f) {
        return switch (f) {
            case R8_UNORM -> 10;
            case R8_SNORM -> 12;
            case R8_UINT -> 13;
            case R8_SINT -> 14;
            case R16_UNORM -> 20;
            case R16_SNORM -> 22;
            case R16_UINT -> 23;
            case R16_SINT -> 24;
            case R16_FLOAT -> 25;
            case RG8_UNORM -> 30;
            case RG8_SNORM -> 32;
            case RG8_UINT -> 33;
            case RG8_SINT -> 34;
            case R32_UINT -> 53;
            case R32_SINT -> 54;
            case R32_FLOAT -> 55;
            case RG16_UNORM -> 60;
            case RG16_SNORM -> 62;
            case RG16_UINT -> 63;
            case RG16_SINT -> 64;
            case RG16_FLOAT -> 65;
            case RGBA8_UNORM -> 70;
            case RGBA8_SNORM -> 72;
            case RGBA8_UINT -> 73;
            case RGBA8_SINT -> 74;
            case RGB10A2_UNORM -> 90;
            case RGB10A2_UINT -> 91;
            case RG11B10_FLOAT -> 92;
            case RG32_UINT -> 103;
            case RG32_SINT -> 104;
            case RG32_FLOAT -> 105;
            case RGBA16_UNORM -> 110;
            case RGBA16_SNORM -> 112;
            case RGBA16_UINT -> 113;
            case RGBA16_SINT -> 114;
            case RGBA16_FLOAT -> 115;
            case RGBA32_UINT -> 123;
            case RGBA32_SINT -> 124;
            case RGBA32_FLOAT -> 125;
            case D16_UNORM -> 250;
            // Minecraft never uses the stencil part, and Apple's chips have no 24 bit depth
            case D32_FLOAT, D32_FLOAT_S8_UINT, D24_UNORM_S8_UINT -> 252;
            case S8_UINT -> 253;
            default -> throw new IllegalArgumentException("Metal has no pixel format " + f);
        };
    }

    /** MTLVertexFormat */
    static int vertex(GpuFormat f) {
        String name = f.name();
        if (name.equals("RGB10A2_UNORM")) {
            return 41;
        }
        int n = f.componentCount();
        String type = name.substring(name.indexOf('_') + 1);
        boolean eight = name.contains("8_"), sixteen = name.contains("16_");
        int more = switch (type) {
            case "UINT" -> eight ? -1 : sixteen ? 11 : 35;
            case "SINT" -> eight ? 2 : sixteen ? 14 : 31;
            case "UNORM" -> eight ? 5 : 17;
            case "SNORM" -> eight ? 8 : 20;
            case "FLOAT" -> sixteen ? 23 : 27;
            default -> throw new IllegalArgumentException("Metal has no vertex format " + f);
        };
        if (n > 1 || !eight && !sixteen) {
            return more + n;
        }
        return switch (type) {
            case "UINT" -> eight ? 45 : 49;
            case "SINT" -> eight ? 46 : 50;
            case "UNORM" -> eight ? 47 : 51;
            case "SNORM" -> eight ? 48 : 52;
            default -> 53;
        };
    }

    /** MTLPrimitiveType; quads and thick lines arrive as indexed triangles */
    static int mode(PrimitiveTopology t) {
        return switch (t) {
            case POINTS -> 0;
            case DEBUG_LINES -> 1;
            case DEBUG_LINE_STRIP -> 2;
            case TRIANGLES, QUADS, LINES -> 3;
            case TRIANGLE_STRIP -> 4;
            case TRIANGLE_FAN -> 100;
        };
    }

    /** MTLCompareFunction */
    static int compare(CompareOp op) {
        return switch (op) {
            case NEVER_PASS -> 0;
            case LESS_THAN -> 1;
            case EQUAL -> 2;
            case LESS_THAN_OR_EQUAL -> 3;
            case GREATER_THAN -> 4;
            case NOT_EQUAL -> 5;
            case GREATER_THAN_OR_EQUAL -> 6;
            case ALWAYS_PASS -> 7;
        };
    }

    /** MTLBlendFactor */
    static int factor(BlendFactor f) {
        return switch (f) {
            case ZERO -> 0;
            case ONE -> 1;
            case SRC_COLOR -> 2;
            case ONE_MINUS_SRC_COLOR -> 3;
            case SRC_ALPHA -> 4;
            case ONE_MINUS_SRC_ALPHA -> 5;
            case DST_COLOR -> 6;
            case ONE_MINUS_DST_COLOR -> 7;
            case DST_ALPHA -> 8;
            case ONE_MINUS_DST_ALPHA -> 9;
            case SRC_ALPHA_SATURATE -> 10;
            case CONSTANT_COLOR -> 11;
            case ONE_MINUS_CONSTANT_COLOR -> 12;
            case CONSTANT_ALPHA -> 13;
            case ONE_MINUS_CONSTANT_ALPHA -> 14;
        };
    }

    /** MTLBlendOperation */
    static int op(BlendOp op) {
        return switch (op) {
            case ADD -> 0;
            case SUBTRACT -> 1;
            case REVERSE_SUBTRACT -> 2;
            case MIN -> 3;
            case MAX -> 4;
        };
    }
}
