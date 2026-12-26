package net.crystall.mod;

import com.mojang.blaze3d.pipeline.RenderPipeline;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gl.RenderPipelines;
import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.gui.ScreenRect;
import net.minecraft.client.gui.render.state.SimpleGuiElementRenderState;
import net.minecraft.client.render.VertexConsumer;
import net.minecraft.client.texture.TextureSetup;
import org.joml.Matrix3x2f;
import org.joml.Matrix3x2fc;

/**
 * Shapes made of coloured rectangles at the size of the screen's own pixels: round corners stay smooth at every GUI
 * scale, and no picture is needed. Each shape is one element for Minecraft, however many rectangles it has.
 */
public final class Paint {
    public static final int ACCENT = 0xFF8B46C8;
    public static final int ACCENT_LIGHT = 0xFFA262DB;
    public static final int PANEL = 0xFF231D2C;
    public static final int DEEP = 0xFF17131C;
    public static final int BUTTON = 0xFF322A3D;
    public static final int BUTTON_LIGHT = 0xFF453A54;
    public static final int EDGE = 0x24FFFFFF;
    public static final int TEXT = 0xFFF6F2FA;
    public static final int SOFT = 0xFFC5BBD1;
    public static final int FAINT = 0xFF8D829B;

    private Paint() {
    }

    /** One quarter of a round corner: runs of pixels {x, y, length, how much of them is covered} */
    private static final Map<Long, float[]> CORNERS = new HashMap<>();

    private static float[] corner(int radius, int ring) {
        return CORNERS.computeIfAbsent((long) radius << 32 | ring, k -> {
            float[] runs = new float[radius * radius * 4];
            int n = 0;
            for (int y = 0; y < radius; y++) {
                float last = 0;
                for (int x = 0; x < radius; x++) {
                    float far = (float) Math.hypot(radius - x - 0.5, radius - y - 0.5);
                    float part = Math.clamp(radius - far + 0.5F, 0, 1);
                    if (ring > 0) {
                        part = Math.min(part, Math.clamp(far - (radius - ring) + 0.5F, 0, 1));
                    }
                    part = Math.round(part * 16) / 16F;
                    if (part > 0 && part == last) {
                        runs[n - 2]++;
                    } else if (part > 0) {
                        runs[n++] = x;
                        runs[n++] = y;
                        runs[n++] = 1;
                        runs[n++] = part;
                    }
                    last = part;
                }
            }
            return Arrays.copyOf(runs, n);
        });
    }

    /** Collects the rectangles of one shape. */
    private static final class Shape implements SimpleGuiElementRenderState {
        private final Matrix3x2fc pose;
        private final ScreenRect scissor;
        private final ScreenRect bounds;
        private float[] places = new float[64];
        private int[] colors = new int[32];
        private int count;

        Shape(DrawContext context, float x, float y, float w, float h) {
            pose = new Matrix3x2f(context.getMatrices());
            scissor = context.scissorStack.peekLast();
            int left = (int) Math.floor(x), top = (int) Math.floor(y);
            ScreenRect all = new ScreenRect(left, top, Math.max(1, (int) Math.ceil(x + w) - left), Math.max(1, (int) Math.ceil(y + h) - top)).transformEachVertex(pose);
            bounds = scissor == null ? all : scissor.intersection(all);
        }

        void add(float x0, float y0, float x1, float y1, int a, int b, int c, int d) {
            if (x1 <= x0 || y1 <= y0) {
                return;
            }
            corners(x0, y0, x0, y1, x1, y1, x1, y0, a, b, c, d);
        }

        /** Four points: top left, bottom left, bottom right, top right */
        void corners(float ax, float ay, float bx, float by, float cx, float cy, float dx, float dy, int a, int b, int c, int d) {
            if (count * 8 == places.length) {
                places = Arrays.copyOf(places, places.length * 2);
                colors = Arrays.copyOf(colors, colors.length * 2);
            }
            int p = count * 8;
            places[p] = ax;
            places[p + 1] = ay;
            places[p + 2] = bx;
            places[p + 3] = by;
            places[p + 4] = cx;
            places[p + 5] = cy;
            places[p + 6] = dx;
            places[p + 7] = dy;
            int q = count * 4;
            colors[q] = a;
            colors[q + 1] = b;
            colors[q + 2] = c;
            colors[q + 3] = d;
            count++;
        }

        void show(DrawContext context) {
            if (count > 0 && bounds != null) {
                context.state.addSimpleElement(this);
            }
        }

        @Override
        public void setupVertices(VertexConsumer out) {
            for (int i = 0; i < count * 4; i++) {
                out.vertex(pose, places[i * 2], places[i * 2 + 1]).color(colors[i]);
            }
        }

        @Override
        public RenderPipeline pipeline() {
            return RenderPipelines.GUI;
        }

        @Override
        public TextureSetup textureSetup() {
            return TextureSetup.empty();
        }

        @Override
        public ScreenRect scissorArea() {
            return scissor;
        }

        @Override
        public ScreenRect bounds() {
            return bounds;
        }
    }

    private static float pixels() {
        return Math.max(1, MinecraftClient.getInstance().getWindow().getScaleFactor());
    }

    /** A filled rectangle with round corners */
    public static void round(DrawContext context, float x, float y, float w, float h, float radius, int color) {
        shape(context, x, y, w, h, radius, 0, color, color);
    }

    /** The same, from one colour on the left to another on the right */
    public static void across(DrawContext context, float x, float y, float w, float h, int left, int right) {
        Shape s = new Shape(context, x, y, w, h);
        s.add(x, y, x + w, y + h, left, left, right, right);
        s.show(context);
    }

    /** Only the edge, `line` wide */
    public static void ring(DrawContext context, float x, float y, float w, float h, float radius, float line, int color) {
        shape(context, x, y, w, h, radius, line, color, color);
    }

    private static void shape(DrawContext context, float x, float y, float w, float h, float radius, float line, int top, int bottom) {
        if (w <= 0 || h <= 0 || (top >>> 24) == 0 && (bottom >>> 24) == 0) {
            return;
        }
        float one = 1 / pixels();
        int r = Math.round(Math.min(radius, Math.min(w, h) / 2) / one);
        int ring = line <= 0 ? 0 : Math.max(1, Math.round(line / one));
        float edge = r * one, wide = ring * one;
        Shape s = new Shape(context, x, y, w, h);
        if (ring == 0) {
            s.add(x + edge, y, x + w - edge, y + edge, top, top, top, top);
            s.add(x, y + edge, x + w, y + h - edge, top, bottom, bottom, top);
            s.add(x + edge, y + h - edge, x + w - edge, y + h, bottom, bottom, bottom, bottom);
        } else {
            float in = Math.max(edge, wide);
            s.add(x + edge, y, x + w - edge, y + wide, top, top, top, top);
            s.add(x + edge, y + h - wide, x + w - edge, y + h, bottom, bottom, bottom, bottom);
            s.add(x, y + in, x + wide, y + h - in, top, bottom, bottom, top);
            s.add(x + w - wide, y + in, x + w, y + h - in, top, bottom, bottom, top);
        }
        float[] runs = corner(r, ring);
        for (int i = 0; i < runs.length; i += 4) {
            float a = runs[i] * one, b = runs[i + 1] * one, l = runs[i + 2] * one;
            int up = fade(top, runs[i + 3]), down = fade(bottom, runs[i + 3]);
            s.add(x + a, y + b, x + a + l, y + b + one, up, up, up, up);
            s.add(x + w - a - l, y + b, x + w - a, y + b + one, up, up, up, up);
            s.add(x + a, y + h - b - one, x + a + l, y + h - b, down, down, down, down);
            s.add(x + w - a - l, y + h - b - one, x + w - a, y + h - b, down, down, down, down);
        }
        s.show(context);
    }

    /** A line between two points */
    public static void line(DrawContext context, float x0, float y0, float x1, float y1, float wide, int color) {
        float length = (float) Math.hypot(x1 - x0, y1 - y0);
        if (length == 0) {
            return;
        }
        float a = (y1 - y0) / length * wide / 2, b = (x0 - x1) / length * wide / 2;
        Shape s = new Shape(context, Math.min(x0, x1) - wide, Math.min(y0, y1) - wide, Math.abs(x1 - x0) + wide * 2, Math.abs(y1 - y0) + wide * 2);
        s.corners(x0 - a, y0 - b, x1 - a, y1 - b, x1 + a, y1 + b, x0 + a, y0 + b, color, color, color, color);
        s.corners(x0 + a, y0 + b, x1 + a, y1 + b, x1 - a, y1 - b, x0 - a, y0 - b, color, color, color, color);
        s.show(context);
    }

    public static void tick(DrawContext context, float x, float y, float size, int color) {
        line(context, x + size * 0.24F, y + size * 0.52F, x + size * 0.45F, y + size * 0.72F, size * 0.12F, color);
        line(context, x + size * 0.41F, y + size * 0.72F, x + size * 0.77F, y + size * 0.3F, size * 0.12F, color);
    }

    public static int fade(int color, float part) {
        return color & 0xFFFFFF | Math.round((color >>> 24) * Math.clamp(part, 0, 1)) << 24;
    }

    /** Between two colours, 0 is the first */
    public static int mix(int a, int b, float part) {
        if (part <= 0) {
            return a;
        }
        if (part >= 1) {
            return b;
        }
        int out = 0;
        for (int shift = 0; shift < 32; shift += 8) {
            int from = a >>> shift & 255, to = b >>> shift & 255;
            out |= Math.round(from + (to - from) * part) << shift;
        }
        return out;
    }

    /** A button as all menus of Crystall have it. warm: how far the pointer is "on" it, 0 to 1 */
    public static void button(DrawContext context, float x, float y, float w, float h, float warm, boolean active, boolean focused, boolean main, float alpha) {
        int color = main ? mix(ACCENT, ACCENT_LIGHT, warm) : mix(BUTTON, BUTTON_LIGHT, warm);
        if (!active) {
            color = 0x99231D2C;
        }
        round(context, x, y, w, h, 4, fade(color, alpha));
        if (focused && active) {
            ring(context, x, y, w, h, 4, 1, fade(main ? 0xFFFFFFFF : ACCENT_LIGHT, alpha));
        } else if (active) {
            ring(context, x, y, w, h, 4, 0.5F, fade(EDGE, alpha));
        }
    }

    /** The switch of a setting. part: 0 off, 1 on, between while it moves */
    public static void toggle(DrawContext context, float x, float y, float part) {
        round(context, x, y, 24, 13, 6.5F, mix(0xFF453A54, ACCENT, part));
        round(context, x + 2 + part * 11, y + 2, 9, 9, 4.5F, 0xFFFFFFFF);
    }

    /** The text, shortened when it is too long */
    public static net.minecraft.text.OrderedText fit(net.minecraft.text.Text text, net.minecraft.client.font.TextRenderer font, int width) {
        if (font.getWidth(text) <= width) {
            return text.asOrderedText();
        }
        net.minecraft.text.StringVisitable dots = net.minecraft.text.StringVisitable.plain("…");
        return net.minecraft.util.Language.getInstance().reorder(net.minecraft.text.StringVisitable.concat(font.trimToWidth(text, Math.max(0, width - font.getWidth(dots))), dots));
    }
}
