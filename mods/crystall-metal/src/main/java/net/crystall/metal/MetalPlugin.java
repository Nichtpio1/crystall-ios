package net.crystall.metal;

import java.util.List;
import java.util.Set;
import net.fabricmc.loader.api.FabricLoader;
import org.objectweb.asm.tree.ClassNode;
import org.spongepowered.asm.mixin.extensibility.IMixinConfigPlugin;
import org.spongepowered.asm.mixin.extensibility.IMixinInfo;

/** Inside the Crystall mod Metal is always there. It leaves Minecraft alone when another renderer was chosen or a mod draws with OpenGL. */
public final class MetalPlugin implements IMixinConfigPlugin {
    public static boolean alone() {
        FabricLoader loader = FabricLoader.getInstance();
        return !"off".equals(System.getProperty("crystall.metal.lib")) && !loader.isModLoaded("sodium") && !loader.isModLoaded("iris")
            && !loader.isModLoaded("vulkanmod") && !loader.isModLoaded("nvidium");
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
