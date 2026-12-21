package net.crystall.metal.shaders;

import java.util.ArrayList;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Map;
import net.minecraft.block.Block;
import net.minecraft.block.BlockState;
import net.minecraft.registry.Registries;
import net.minecraft.state.property.Property;
import net.minecraft.util.Identifier;

/** block.properties: the numbers a shader pack gives to blocks */
public final class BlockIds {
    private final Map<BlockState, Integer> ids = new IdentityHashMap<>();

    public BlockIds(ShaderPack pack) {
        for (Map.Entry<String, String> e : pack.propertiesFile("block.properties").entrySet()) {
            if (!e.getKey().startsWith("block.")) {
                continue;
            }
            int id;
            try {
                id = Integer.parseInt(e.getKey().substring(6).strip());
            } catch (NumberFormatException x) {
                continue;
            }
            if (id < 0 || id > 65534) {
                continue;
            }
            for (String entry : e.getValue().strip().split("\\s+")) {
                this.add(entry, id);
            }
        }
    }

    private void add(String entry, int id) {
        List<String> parts = new ArrayList<>(List.of(entry.split(":")));
        String space = "minecraft";
        String name = parts.remove(0);
        if (!parts.isEmpty() && !parts.get(0).contains("=")) {
            space = name;
            name = parts.remove(0);
        }
        Identifier key = Identifier.tryParse(space, name);
        if (key == null || !Registries.BLOCK.containsId(key)) {
            return;
        }
        Block block = Registries.BLOCK.get(key);
        states:
        for (BlockState s : block.getStateManager().getStates()) {
            for (String p : parts) {
                int eq = p.indexOf('=');
                if (eq < 0) {
                    continue;
                }
                Property<?> property = block.getStateManager().getProperty(p.substring(0, eq));
                if (property == null || !List.of(p.substring(eq + 1).split(",")).contains(value(s, property))) {
                    continue states;
                }
            }
            this.ids.putIfAbsent(s, id);
        }
    }

    private static <T extends Comparable<T>> String value(BlockState s, Property<T> p) {
        return p.name(s.get(p));
    }

    /** -1 when the pack does not mention the block */
    public int get(BlockState state) {
        return this.ids.getOrDefault(state, -1);
    }
}
