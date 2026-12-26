package net.crystall.metal;

import com.mojang.logging.LogUtils;
import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import org.slf4j.Logger;

/** The native side (native/crystall_metal.mm). */
public final class CM {
    public static final Logger LOGGER = LogUtils.getLogger();
    /** Android: the same mod with native/../vulkan in place of Metal */
    public static final boolean VULKAN = !System.getProperty("os.name", "").toLowerCase().contains("mac") && !System.getProperty("os.name", "").toLowerCase().contains("ios");
    public static final String API = VULKAN ? "Vulkan" : "Metal";
    private static Boolean usable;

    private CM() {
    }

    /** Whether this device draws with Metal. Otherwise the mod does nothing and Minecraft uses OpenGL. */
    public static synchronized boolean usable() {
        if (usable == null) {
            usable = false;
            if (!MetalPlugin.alone()) {
                return false;
            }
            String file = System.getProperty("crystall.metal.lib");
            boolean apple = System.getProperty("os.name", "").toLowerCase().contains("mac") || System.getProperty("os.name", "").toLowerCase().contains("ios");
            if (file == null && !apple || "off".equals(file)) {
                return false;
            }
            try {
                if (file != null) {
                    System.load(file);
                } else {
                    load();
                }
                usable = true;
            } catch (IOException | UnsatisfiedLinkError e) {
                LOGGER.warn("Crystall {} is not available: {}", API, e.getMessage());
            }
        }
        return usable;
    }

    /** On a Mac the engine is in the mod. Crystall for iOS has it among its own libraries. */
    private static void load() throws IOException {
        try (InputStream in = CM.class.getResourceAsStream("/crystall/libcrystallmetal.dylib")) {
            if (in == null) {
                System.loadLibrary("crystallmetal");
                return;
            }
            Path file = Files.createTempFile("crystallmetal", ".dylib");
            try {
                Files.copy(in, file, StandardCopyOption.REPLACE_EXISTING);
                System.load(file.toString());
            } finally {
                Files.deleteIfExists(file);  // it stays open
            }
        }
    }

    /** A window or a CAMetalLayer; 0: only starts Metal */
    static native String init(long surface);

    static native int limit(int what);

    static native int name(String name);

    static native long newBuffer(long size, int usage);

    static native long contents(long buffer);

    static native long newTexture(int format, int width, int height, int layers, int mips, int usage, String label);

    static native long newView(long texture, int base, int levels);

    static native long newSampler(boolean clampU, boolean clampV, boolean linearMin, boolean linearMag, int anisotropy, float maxLod, boolean compare);

    static native long newPipeline(
        String label, String vertex, String fragment, int[] state, float biasConstant, float biasSlope,
        String[] attributeNames, int[] attributes, String[] texelNames, int[] texelFormats, int[] targets, int[] formats
    );

    static native long newPipelineFull(
        String label, String vertex, String fragment, byte[] vertexCode, byte[] fragmentCode, int[] state, float biasConstant, float biasSlope,
        String[] attributeNames, int[] attributes, int[] buffers, String[] bindings, int[] texelFormats, int[] targets, int[] formats
    );

    static native long newCompute(String label, String source);

    static native boolean pipelineOk(long pipeline);

    static native int blockSize();

    static native long submit(long block, int length);

    static native long done();

    static native boolean await(long serial, long nanos);

    static native long gpuTime();

    static native void vsync(boolean on);

    static native void copyPixels(long source, long sourceRow, int sourceChannels, long target, long targetRow, int targetChannels, int width, int height);
}
