package net.crystall.metal.fast;

import com.mojang.blaze3d.pipeline.RenderPipeline;
import com.mojang.blaze3d.platform.DepthTestFunction;
import com.mojang.blaze3d.shaders.ShaderType;
import com.mojang.blaze3d.systems.RenderPass;
import com.mojang.blaze3d.systems.RenderSystem;
import com.mojang.blaze3d.textures.FilterMode;
import com.mojang.blaze3d.vertex.VertexFormat;
import java.util.OptionalInt;
import net.crystall.metal.MetalDevice;
import net.crystall.metal.ShaderRenderer;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gl.Framebuffer;
import net.minecraft.client.gl.SimpleFramebuffer;
import net.minecraft.client.render.VertexFormats;
import net.minecraft.util.Identifier;
import org.jspecify.annotations.Nullable;

/**
 * Draws the world in a smaller picture and makes it large again. Hearts, items and menus are drawn afterwards, as sharp as
 * ever. With Metal, Apple's MetalFX does it where it is there; otherwise the small shader below.
 */
public final class Upscale {
    private static final int[] STEPS = {100, 85, 77, 67, 59, 50};

    /** MinecraftClient lets its picture be exchanged */
    public interface Client {
        void crystall$framebuffer(Framebuffer f);
    }

    private static @Nullable Framebuffer small, large;

    private Upscale() {
    }

    // ---- how small

    private static int step;
    private static long last, slow, good, wait = 15_000_000_000L, raised;
    private static double frame, chip;

    /** In percent */
    public static int now() {
        int wanted = Fast.scale();
        return wanted == 0 ? STEPS[step] : Math.clamp(wanted, 25, 100);
    }

    /**
     * Automatic: a smaller picture only when the graphics chip is what holds the game back, and a larger one again when
     * there is time left. Making new pictures takes a moment, so this changes seldom.
     */
    private static void measure(MinecraftClient client) {
        long time = System.nanoTime(), took = time - last;
        last = time;
        if (Fast.scale() != 0 || took > 250_000_000L || client.currentScreen != null || client.isPaused()) {
            slow = good = 0;
            return;
        }
        double gpu = MetalDevice.gpuMillis();
        if (gpu <= 0) {
            return;
        }
        frame += (took / 1e6 - frame) * 0.05;
        chip += (gpu - chip) * 0.05;
        int limit = client.options.getMaxFps().getValue(), screen = client.getWindow().getRefreshRate();
        double goal = 1000.0 / Math.min(limit >= 260 ? 1000 : Math.max(limit, 10), screen > 0 ? screen : 60);
        if (frame > goal * 1.08 && chip > frame * 0.8) {
            good = 0;
            slow += took;
            if (slow > 1_500_000_000L && step < STEPS.length - 1) {
                if (time - raised < 12_000_000_000L) {
                    wait = Math.min(wait * 2, 240_000_000_000L);
                }
                change(step + 1);
            }
        } else if (frame < goal * 1.04 && step > 0) {
            slow = 0;
            good += took;
            double larger = (double) STEPS[step - 1] / STEPS[step];
            if (good > wait || good > 5_000_000_000L && chip * larger * larger < goal * 0.6) {
                raised = time;
                change(step - 1);
            }
        } else {
            slow = good = 0;
        }
    }

    private static void change(int to) {
        step = to;
        slow = good = 0;
    }

    // ---- the pictures

    public static void begin(MinecraftClient client) {
        measure(client);
        int percent = now();
        Framebuffer main = client.getFramebuffer();
        if (percent >= 100 || main.textureWidth < 320) {
            if (small != null) {
                small.delete();
                small = null;
            }
            ShaderRenderer.larger = null;
            return;
        }
        int w = Math.max(2, (main.textureWidth * percent + 50) / 100 & ~1), h = Math.max(2, (main.textureHeight * percent + 50) / 100 & ~1);
        if (small == null) {
            small = new SimpleFramebuffer("Crystall world", w, h, true);
        } else if (small.textureWidth != w || small.textureHeight != h) {
            small.resize(w, h);
        }
        var encoder = RenderSystem.getDevice().createCommandEncoder();
        encoder.clearColorAndDepthTextures(small.getColorAttachment(), 0, small.getDepthAttachment(), 1);
        large = main;
        ShaderRenderer.larger = main;
        ((Client) client).crystall$framebuffer(small);
    }

    public static void end(MinecraftClient client) {
        if (large == null) {
            return;
        }
        Framebuffer to = large;
        large = null;
        ((Client) client).crystall$framebuffer(to);
        ShaderRenderer.larger = null;
        if (ShaderRenderer.enlarges()) {
            return; // it is there already
        }
        if (RenderSystem.getDevice() instanceof MetalDevice metal && metal.upscale(small.getColorAttachmentView(), to.getColorAttachmentView())) {
            return;
        }
        RenderSystem.getDevice().precompilePipeline(ENLARGE, (id, kind) -> kind == ShaderType.VERTEX ? VERTEX : FRAGMENT);
        try (RenderPass pass = RenderSystem.getDevice().createCommandEncoder().createRenderPass(() -> "Crystall larger", to.getColorAttachmentView(), OptionalInt.empty())) {
            pass.setPipeline(ENLARGE);
            pass.bindTexture("InSampler", small.getColorAttachmentView(), RenderSystem.getSamplerCache().get(FilterMode.LINEAR));
            pass.draw(0, 3);
        }
    }

    private static final RenderPipeline ENLARGE = RenderPipeline.builder().withLocation(Identifier.of("crystall-metal", "pipeline/larger"))
        .withVertexShader(Identifier.of("crystall-metal", "larger")).withFragmentShader(Identifier.of("crystall-metal", "larger")).withSampler("InSampler")
        .withDepthTestFunction(DepthTestFunction.NO_DEPTH_TEST).withDepthWrite(false).withVertexFormat(VertexFormats.EMPTY, VertexFormat.DrawMode.TRIANGLES).build();

    private static final String VERTEX = """
        #version 330
        out vec2 uv;
        void main() {
            uv = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
            gl_Position = vec4(uv * 2.0 - 1.0, 0.0, 1.0);
        }
        """;

    /** Catmull-Rom with five looks at the picture instead of sixteen; it stays between the neighbours, so edges get no rims */
    private static final String FRAGMENT = """
        #version 330
        uniform sampler2D InSampler;
        in vec2 uv;
        out vec4 fragColor;
        void main() {
            vec2 size = vec2(textureSize(InSampler, 0)), one = 1.0 / size;
            vec2 at = uv * size, mid = floor(at - 0.5) + 0.5, f = at - mid;
            vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f)), w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
            vec2 w2 = f * (0.5 + f * (2.0 - 1.5 * f)), w3 = f * f * (-0.5 + 0.5 * f), w12 = w1 + w2;
            vec2 p0 = (mid - 1.0) * one, p3 = (mid + 2.0) * one, p12 = (mid + w2 / w12) * one;
            vec3 c = texture(InSampler, p12).rgb, up = texture(InSampler, vec2(p12.x, p0.y)).rgb, down = texture(InSampler, vec2(p12.x, p3.y)).rgb;
            vec3 left = texture(InSampler, vec2(p0.x, p12.y)).rgb, right = texture(InSampler, vec2(p3.x, p12.y)).rgb;
            float a = w12.x * w12.y, b = w12.x * w0.y, d = w12.x * w3.y, e = w0.x * w12.y, g = w3.x * w12.y;
            vec3 sum = (c * a + up * b + down * d + left * e + right * g) / (a + b + d + e + g);
            vec3 near = textureLod(InSampler, mid * one, 0.0).rgb, nx = textureLod(InSampler, (mid + vec2(1.0, 0.0)) * one, 0.0).rgb;
            vec3 ny = textureLod(InSampler, (mid + vec2(0.0, 1.0)) * one, 0.0).rgb, nxy = textureLod(InSampler, (mid + 1.0) * one, 0.0).rgb;
            fragColor = vec4(clamp(sum, min(min(near, nx), min(ny, nxy)), max(max(near, nx), max(ny, nxy))), 1.0);
        }
        """;
}
