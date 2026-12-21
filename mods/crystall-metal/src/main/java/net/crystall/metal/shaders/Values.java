package net.crystall.metal.shaders;

import java.util.Locale;
import net.minecraft.client.MinecraftClient;
import net.minecraft.registry.RegistryKeys;
import net.minecraft.util.Identifier;

/** Numbers shader packs use for things of the game. */
final class Values {
    private Values() {
    }

    static int biomeId(String name) {
        var world = MinecraftClient.getInstance().world;
        if (world == null) {
            return -1;
        }
        var biomes = world.getRegistryManager().getOrThrow(RegistryKeys.BIOME);
        var biome = biomes.get(Identifier.ofVanilla(name.toLowerCase(Locale.ROOT)));
        return biome == null ? -1 : biomes.getRawId(biome);
    }
}
