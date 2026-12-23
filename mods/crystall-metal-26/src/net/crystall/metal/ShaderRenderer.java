//#if 26.3
//#if packs
//#else
package net.crystall.metal;

import mc.GpuTexture;
import mc.GpuTextureView;
import org.jspecify.annotations.Nullable;

/** Stands in where shader packs do not work yet (see PACKS in build.py). */
final class ShaderRenderer {
    private ShaderRenderer() {
    }

    static boolean redirects(@Nullable GpuTextureView color) {
        return false;
    }

    static boolean redirects(@Nullable GpuTexture color) {
        return false;
    }

    static boolean drawing() {
        return false;
    }

    static void beginPass(@Nullable GpuTextureView depth) {
    }

    static long pipeline(MetalPipeline p, MetalDevice device) {
        return 0;
    }

    static @Nullable String alias(String name) {
        return null;
    }

    static long crisp() {
        return 0;
    }
}
//#end
//#end
