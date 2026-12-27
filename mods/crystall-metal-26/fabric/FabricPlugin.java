package net.crystall.metal.agent;

import java.util.List;
import java.util.ListIterator;
import java.util.Set;
import org.objectweb.asm.ClassReader;
import org.objectweb.asm.ClassWriter;
import org.objectweb.asm.tree.AbstractInsnNode;
import org.objectweb.asm.tree.ClassNode;
import org.objectweb.asm.tree.FrameNode;
import org.objectweb.asm.tree.MethodNode;
import org.spongepowered.asm.mixin.extensibility.IMixinConfigPlugin;
import org.spongepowered.asm.mixin.extensibility.IMixinInfo;

/**
 * Crystall Metal as a Fabric mod: the empty mixin "Places" names the classes, and each one gets the changes of the agent
 * here, after those of all other mods.
 */
public final class FabricPlugin implements IMixinConfigPlugin {
    private final ClassLoader loader = FabricPlugin.class.getClassLoader();
    private String version = "";

    @Override
    public void onLoad(String mixins) {
        // Elsewhere the mod does nothing. The tests name an engine of their own
        if (!System.getProperty("os.name", "").toLowerCase().contains("mac") && System.getProperty("crystall.metal.lib") == null) {
            return;
        }
        try {
            this.version = MetalAgent.fitting(this.loader);
        } catch (Exception e) {
            System.err.println("[Crystall Metal] Could not look at this Minecraft, OpenGL stays: " + e);
        }
    }

    @Override
    public boolean shouldApplyMixin(String target, String mixin) {
        return !this.version.isEmpty();
    }

    @Override
    public void postApply(String target, ClassNode node, String mixin, IMixinInfo info) {
        String name = target.replace('.', '/');
        try {
            if (Patches.supports(this.version) && Patches.wants(name) && !name.equals(MetalAgent.chooser(this.version))) {
                FabricPatches.apply(node, Patches.of(name, this.version));
                return;
            }
            // Mixin makes the frames anew at the end, and those from before the other mods' changes may be wrong
            for (MethodNode m : node.methods) {
                for (ListIterator<AbstractInsnNode> i = m.instructions.iterator(); i.hasNext(); ) {
                    if (i.next() instanceof FrameNode) {
                        i.remove();
                    }
                }
            }
            ClassWriter writer = new ClassWriter(ClassWriter.COMPUTE_MAXS);
            node.accept(writer);
            byte[] changed = MetalAgent.change(name, writer.toByteArray(), this.loader, this.version);
            if (changed == null) {
                return;
            }
            ClassNode now = new ClassNode();
            new ClassReader(changed).accept(now, ClassReader.SKIP_FRAMES);
            node.methods = now.methods;
            node.fields = now.fields;
            if (name.equals(MetalAgent.chooser(this.version))) {
                System.out.println("[Crystall Metal] Metal takes the place of OpenGL (mod for " + this.version + ")");
            }
        } catch (Throwable e) {
            MetalAgent.failed(name, e);
        }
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
}
