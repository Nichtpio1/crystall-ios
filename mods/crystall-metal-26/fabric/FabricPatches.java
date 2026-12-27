package net.crystall.metal.agent;

import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.TreeSet;
import org.objectweb.asm.Opcodes;
import org.objectweb.asm.Type;
import org.objectweb.asm.tree.AbstractInsnNode;
import org.objectweb.asm.tree.ClassNode;
import org.objectweb.asm.tree.InsnList;
import org.objectweb.asm.tree.InsnNode;
import org.objectweb.asm.tree.JumpInsnNode;
import org.objectweb.asm.tree.LabelNode;
import org.objectweb.asm.tree.MethodInsnNode;
import org.objectweb.asm.tree.MethodNode;
import org.objectweb.asm.tree.VarInsnNode;

/**
 * The same as Patches.apply, but on the classes as Mixin holds them. Other mods' changes may be half done at this moment,
 * and Java's own class file tools do not take such code.
 */
final class FabricPatches {
    private FabricPatches() {
    }

    static void apply(ClassNode node, List<Patches.Patch> here) {
        Set<Patches.Patch> done = new HashSet<>();
        for (MethodNode m : node.methods) {
            for (Patches.Patch p : here) {
                // The names of lambdas end with a number that may change
                boolean named = p.method().endsWith("$") ? m.name.startsWith(p.method()) : m.name.equals(p.method());
                if (named && m.instructions.size() > 0 && m.desc.startsWith(p.start()) && insert(m, p)) {
                    done.add(p);
                }
            }
        }
        Set<String> left = new TreeSet<>();
        here.stream().filter(p -> !done.contains(p)).forEach(p -> left.add(p.name()));
        if (!left.isEmpty()) {
            Patches.missing(String.join(", ", left));
        }
    }

    private static MethodInsnNode call(Patches.Patch p) {
        return new MethodInsnNode(Opcodes.INVOKESTATIC, "net/crystall/metal/Hooks", p.hook(), p.type(), false);
    }

    private static boolean insert(MethodNode m, Patches.Patch p) {
        if (p.place() == Patches.Place.START || p.place() == Patches.Place.UNLESS) {
            InsnList first = load(m, p);
            if (first == null) {
                return false;
            }
            first.add(call(p));
            if (p.place() == Patches.Place.UNLESS) {
                LabelNode on = new LabelNode();
                first.add(new JumpInsnNode(Opcodes.IFEQ, on));
                first.add(new InsnNode(Opcodes.RETURN));
                first.add(on);
            }
            m.instructions.insert(first);
            return true;
        }
        boolean found = false;
        for (AbstractInsnNode i : m.instructions.toArray()) {
            if (p.place() == Patches.Place.RESULT) {
                if (i.getOpcode() >= Opcodes.IRETURN && i.getOpcode() <= Opcodes.ARETURN) {
                    m.instructions.insertBefore(i, call(p));
                    found = true;
                }
            } else if (i instanceof MethodInsnNode c && (c.owner + "." + c.name).endsWith("/" + p.call()) && fits(c, p)) {
                if (p.place() == Patches.Place.BEFORE) {
                    m.instructions.insertBefore(i, call(p));
                } else {
                    m.instructions.insert(i, call(p));
                }
                found = true;
            }
        }
        return found;
    }

    /** It takes the last argument, or the object when there are none; or the result; or nothing */
    private static boolean fits(MethodInsnNode c, Patches.Patch p) {
        Type[] takes = Type.getArgumentTypes(p.type()), given = Type.getArgumentTypes(c.desc);
        Type top = p.place() == Patches.Place.AFTER ? Type.getReturnType(c.desc) : given.length > 0 ? given[given.length - 1] : Type.getObjectType(c.owner);
        return takes.length == 0 || takes[0].equals(top);
    }

    /** The arguments the hook asks for, by their types; null: not all are there */
    private static InsnList load(MethodNode m, Patches.Patch p) {
        InsnList list = new InsnList();
        for (Type want : Type.getArgumentTypes(p.type())) {
            int found = want.getInternalName().endsWith("/Screen") ? 0 : -1, slot = (m.access & Opcodes.ACC_STATIC) != 0 ? 0 : 1;
            for (Type have : Type.getArgumentTypes(m.desc)) {
                if (found < 0 && (have.equals(want) || have.getDescriptor().replace(";", "c;").equals(want.getDescriptor()))) {
                    found = slot;
                }
                slot += have.getSize();
            }
            if (found < 0) {
                return null;
            }
            list.add(new VarInsnNode(Opcodes.ALOAD, found));
        }
        return list;
    }
}
