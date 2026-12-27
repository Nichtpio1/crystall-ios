// Only for the test build: starts Minecraft from before 1.6 as its own launcher wrapper does (it sets the game folder,
// then calls main), and keeps the game on the first thread, where macOS wants the window.
// Copyright (C) 2026 Nichtpino1. GPL-3.0-or-later, see LICENSE in the repository.
package crystalltest;

import java.io.File;
import java.lang.instrument.ClassFileTransformer;
import java.lang.instrument.Instrumentation;
import java.lang.reflect.Field;
import java.lang.reflect.Modifier;
import java.security.ProtectionDomain;
import org.objectweb.asm.*;

public class Start {
    public static void premain(String args, Instrumentation instrumentation) {
        instrumentation.addTransformer(new ClassFileTransformer() {
            public byte[] transform(ClassLoader loader, String name, Class<?> was, ProtectionDomain domain, byte[] bytes) {
                // The size of the window, as in the app
                boolean classic = "net/minecraft/launchwrapper/injector/AlphaVanillaTweakInjector".equals(name);
                if (classic) return net.kdt.pojavlaunch.PojavClassLoader.resized(bytes, 854, 480, 1024, 640);
                if (name != null && name.endsWith("/RubyDung")) net.kdt.pojavlaunch.PojavClassLoader.resized(bytes, 1024, 768, 1024, 640);
                if (name == null || name.indexOf('/') >= 0 && !name.startsWith("net/minecraft/") && !name.startsWith("com/mojang/")) return null;
                // Before Alpha the game's thread has no name: there every thread that a main method starts is it
                final boolean old = name.startsWith("com/mojang/");
                final boolean[] changed = {false};
                ClassReader reader = new ClassReader(bytes);
                ClassWriter writer = new ClassWriter(reader, 0);
                reader.accept(new ClassVisitor(Opcodes.ASM4, writer) {
                    public MethodVisitor visitMethod(int access, String method, String desc, String signature, String[] thrown) {
                        final String start = old && method.equals("main") ? "run" : "start";
                        return new MethodVisitor(Opcodes.ASM4, super.visitMethod(access, method, desc, signature, thrown)) {
                            public void visitMethodInsn(int opcode, String owner, String called, String type) {
                                if (opcode == Opcodes.INVOKEVIRTUAL && owner.equals("java/lang/Thread") && called.equals("start") && type.equals("()V")) {
                                    changed[0] = true;
                                    super.visitMethodInsn(Opcodes.INVOKESTATIC, "crystalltest/Start", start, "(Ljava/lang/Thread;)V");
                                } else super.visitMethodInsn(opcode, owner, called, type);
                            }
                        };
                    }
                }, 0);
                return changed[0] ? writer.toByteArray() : null;
            }
        });
    }

    public static void run(Thread thread) {
        System.out.println("[Test] " + thread.getName() + " runs on the first thread");
        thread.run();
    }

    // Classic's game thread has no name of its own, only its class says what it is
    private static boolean taken;
    private static boolean classic(Thread thread) {
        if (taken) return false; // Classic 0.30 has more threads like that one
        try {
            Field target = Thread.class.getDeclaredField("target");
            target.setAccessible(true);
            Object run = target.get(thread);
            return taken = run != null && thread.getName().startsWith("Thread-") && run.getClass().getName().startsWith("com.mojang.minecraft.");
        } catch (ReflectiveOperationException e) {
            return false;
        }
    }

    public static void start(Thread thread) {
        if (thread.getName().equals("Minecraft main thread") || classic(thread)) {
            System.out.println("[Test] the game runs on the first thread");
            thread.run();
        } else thread.start();
    }

    public static void main(String[] args) throws Throwable {
        Class<?> game = Class.forName("net.minecraft.client.Minecraft");
        for (Field field : game.getDeclaredFields()) {
            if (field.getType() == File.class && Modifier.isStatic(field.getModifiers())) {
                field.setAccessible(true);
                field.set(null, new File(args[0]));
                break;
            }
        }
        game.getMethod("main", String[].class).invoke(null, new Object[]{new String[]{"Test", "-"}});
    }
}
