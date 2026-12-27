package net.crystall.metal.fast;

import java.util.List;
import java.util.Set;
import net.fabricmc.loader.api.FabricLoader;
import org.objectweb.asm.tree.ClassNode;
import org.spongepowered.asm.mixin.extensibility.IMixinConfigPlugin;
import org.spongepowered.asm.mixin.extensibility.IMixinInfo;

/** Sodium and the others draw the world their own way */
public final class FastPlugin implements IMixinConfigPlugin {
    public static boolean alone() {
        FabricLoader loader = FabricLoader.getInstance();
        for (String other : new String[] {"sodium", "iris", "vulkanmod", "nvidium", "canvas"}) {
            if (loader.isModLoaded(other)) {
                return false;
            }
        }
        return true;
    }

    @Override
    public boolean shouldApplyMixin(String target, String mixin) {
        return alone();
    }

    @Override
    public void onLoad(String mixinPackage) {
    }

    @Override
    public String getRefMapperConfig() {
        return null;
    }

    @Override
    public void acceptTargets(Set<String> mine, Set<String> others) {
    }

    @Override
    public List<String> getMixins() {
        return null;
    }

    @Override
    public void preApply(String target, ClassNode node, String mixin, IMixinInfo info) {
    }

    @Override
    public void postApply(String target, ClassNode node, String mixin, IMixinInfo info) {
    }
}
