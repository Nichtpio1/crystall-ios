package net.crystall.metal.test;

import com.mojang.blaze3d.systems.RenderSystem;
import net.minecraft.client.MinecraftClient;

/** One picture of the game with the world in it. MinecraftClient.render(false) leaves the world out, and render(true) also ticks. */
final class Picture {
    private Picture() {
    }

    static void draw(MinecraftClient client) {
        try (var scope = client.worldRenderer.startDrawingGizmos()) {
            var to = client.getFramebuffer();
            RenderSystem.getDevice().createCommandEncoder().clearColorAndDepthTextures(to.getColorAttachment(), 0, to.getDepthAttachment(), 1.0);
            client.gameRenderer.render(client.getRenderTickCounter(), true);
            to.blitToScreen();
            client.getWindow().swapBuffers(null);
        }
    }
}
