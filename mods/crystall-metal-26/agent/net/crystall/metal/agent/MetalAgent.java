package net.crystall.metal.agent;

import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.lang.instrument.ClassFileTransformer;
import java.lang.instrument.Instrumentation;
import java.lang.reflect.Method;
import java.nio.charset.StandardCharsets;
import java.security.ProtectionDomain;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Puts Crystall Metal into Minecraft 26.1 and later without a mod loader. Minecraft asks one class which graphics
 * backends it may try (OpenGL, Vulkan). When that class is loaded, both names in it become the Metal backend, and the
 * classes of the backend are added next to Minecraft's own. It is the same with Fabric or without it. For shader packs a
 * few more classes get calls to the backend (see Patches).
 */
public final class MetalAgent implements ClassFileTransformer {
    private static final String LIST = "net/minecraft/client/PreferredGraphicsApi";
    /** 26.1 has no such class: there the game itself makes the only backend */
    private static final String GAME = "net/minecraft/client/Minecraft";
    private static final String METAL = "net/crystall/metal/MetalBackend";
    private final Instrumentation instrumentation;

    private MetalAgent(Instrumentation instrumentation) {
        this.instrumentation = instrumentation;
    }

    public static void premain(String args, Instrumentation instrumentation) {
        instrumentation.addTransformer(new MetalAgent(instrumentation));
    }

    @Override
    public byte[] transform(Module module, ClassLoader loader, String name, Class<?> redefined, ProtectionDomain domain, byte[] code) {
        if (name == null || loader == null || !LIST.equals(name) && !GAME.equals(name) && !name.endsWith("/vulkan/VulkanBackend") && !Patches.wants(name)) {
            return null;
        }
        try {
            String version = this.version(loader);
            byte[] changed = version.isEmpty() ? null : change(name, code, loader, version);
            if (changed != null && name.equals(chooser(version))) {
                this.define(module, loader, domain, version);
                System.out.println("[Crystall Metal] Metal takes the place of OpenGL (backend for " + version + ")");
            }
            return changed;
        } catch (Throwable e) {
            failed(name, e);
            return null;
        }
    }

    /** The class that chooses the graphics */
    static String chooser(String version) {
        return version.equals("26.1") ? GAME : LIST;
    }

    /** What becomes of one of Minecraft's classes; null: it stays as it is */
    static byte[] change(String name, byte[] code, ClassLoader loader, String version) throws IOException {
        if (name.endsWith("/vulkan/VulkanBackend")) {
            return Patches.noVulkan(code);
        }
        if (name.equals(chooser(version))) {
            return rename(code);
        }
        return Patches.supports(version) && Patches.wants(name) ? Patches.apply(name, code, loader, version) : null;
    }

    static void failed(String name, Throwable e) {
        if (name.endsWith("/vulkan/VulkanBackend")) {
            System.err.println("[Crystall Metal] Minecraft tries Vulkan too: " + e);
        } else if (!LIST.equals(name) && !GAME.equals(name)) {
            Patches.missing(name + " (" + e + ")");
        } else {
            System.err.println("[Crystall Metal] Could not start, OpenGL stays: " + e);
        }
        e.printStackTrace();
    }

    /** For build.py: the classes that are changed in a version, one in each line */
    public static void main(String[] args) {
        System.out.println(chooser(args[0]));
        Patches.owners(args[0]).forEach(System.out::println);
    }

    private String version;

    /** Which build of the backend fits; empty: none. Asked for by whichever of the classes is loaded first. */
    private synchronized String version(ClassLoader loader) throws IOException {
        if (this.version == null) {
            this.version = "";
            this.version = fitting(loader);
        }
        return this.version;
    }

    static String fitting(ClassLoader loader) throws IOException {
        String found;
        try (InputStream in = loader.getResourceAsStream(LIST + ".class")) {
            found = in == null ? null : version(in.readAllBytes(), loader);
        }
        if (found == null) {
            try (InputStream in = loader.getResourceAsStream(GAME + ".class")) {
                if (in != null && new String(in.readAllBytes(), StandardCharsets.ISO_8859_1).contains("com/mojang/blaze3d/opengl/GlBackend")) {
                    found = "26.1";
                }
            }
        }
        if (found == null) {
            System.err.println("[Crystall Metal] This Minecraft chooses its graphics in an unknown way, OpenGL stays");
            return "";
        }
        String unknown = unknown(loader, found);
        if (unknown != null) {
            System.err.println("[Crystall Metal] This Minecraft is newer than the Metal backend (" + unknown + "), OpenGL stays");
            return "";
        }
        return found;
    }

    /** Which build of the backend fits */
    private static String version(byte[] code, ClassLoader loader) {
        String text = new String(code, StandardCharsets.ISO_8859_1);
        return text.contains("com/mojang/renderpearl/backend/opengl/GlBackend") ? (loader.getResource("com/mojang/renderpearl/api/pipeline/RenderPassLayout.class") == null ? "26.3" : "26.4") : text.contains("com/mojang/blaze3d/opengl/GlBackend") ? "26.2" : null;
    }

    /** Something a backend has to do here that ours was not built for, or null. "known.txt": class, then its method types. */
    private static String unknown(ClassLoader loader, String version) throws IOException {
        try (InputStream list = MetalAgent.class.getResourceAsStream("/crystall/" + version + "/known.txt")) {
            if (list == null) {
                return "made for another version, this is " + version;
            }
            for (String line : new String(list.readAllBytes(), StandardCharsets.UTF_8).lines().toList()) {
                String[] words = line.split(" ");
                try (InputStream in = loader.getResourceAsStream(words[0] + ".class")) {
                    if (in == null) {
                        return words[0] + " is missing";
                    }
                    for (String type : types(in.readAllBytes())) {
                        if (!Set.of(words).contains(type)) {
                            return words[0] + " " + type;
                        }
                    }
                }
            }
        }
        return null;
    }

    private static List<String> types(byte[] code) throws IOException {
        List<String> found = new ArrayList<>();
        DataInputStream in = new DataInputStream(new ByteArrayInputStream(code));
        in.readLong();
        int count = in.readUnsignedShort();
        for (int i = 1; i < count; i++) {
            int tag = in.readUnsignedByte();
            if (tag == 1) {
                String s = in.readUTF();
                if (s.startsWith("(") && s.contains(")") && !s.contains("<") && !s.contains(" ")) {
                    found.add(s);
                }
            } else {
                in.skipBytes(tag == 5 || tag == 6 ? 8 : tag == 15 ? 3 : tag == 7 || tag == 8 || tag == 16 || tag == 19 || tag == 20 ? 2 : 4);
                i += tag == 5 || tag == 6 ? 1 : 0;
            }
        }
        return found;
    }

    /** Changes the names in the constant pool; everything else in the class stays as it is. */
    private static byte[] rename(byte[] code) throws IOException {
        DataInputStream in = new DataInputStream(new ByteArrayInputStream(code));
        ByteArrayOutputStream bytes = new ByteArrayOutputStream(code.length + 64);
        DataOutputStream out = new DataOutputStream(bytes);
        out.writeInt(in.readInt());
        out.writeInt(in.readInt());
        int count = in.readUnsignedShort();
        out.writeShort(count);
        for (int i = 1; i < count; i++) {
            int tag = in.readUnsignedByte();
            out.writeByte(tag);
            switch (tag) {
                case 1 -> {
                    String s = in.readUTF();
                    out.writeUTF(s.endsWith("/opengl/GlBackend") || s.endsWith("/vulkan/VulkanBackend") ? METAL : s.replaceAll("Lcom/mojang/[a-z0-9/]+/(GlBackend|VulkanBackend);", "L" + METAL + ";"));
                }
                case 3, 4, 9, 10, 11, 12, 17, 18 -> out.writeInt(in.readInt());
                case 5, 6 -> {
                    out.writeLong(in.readLong());
                    i++;
                }
                case 7, 8, 16, 19, 20 -> out.writeShort(in.readUnsignedShort());
                case 15 -> {
                    out.writeByte(in.readUnsignedByte());
                    out.writeShort(in.readUnsignedShort());
                }
                default -> throw new IOException("Unknown constant " + tag);
            }
        }
        in.transferTo(out);
        return bytes.toByteArray();
    }

    private void define(Module minecraft, ClassLoader loader, ProtectionDomain domain, String version) throws Exception {
        Module base = Object.class.getModule();
        this.instrumentation.redefineModule(base, Set.of(), Map.of(), Map.of("java.lang", Set.of(MetalAgent.class.getModule())), Set.of(), Map.of());
        if (minecraft.isNamed()) {
            this.instrumentation.redefineModule(minecraft, Set.of(loader.getUnnamedModule()), Map.of(), Map.of(), Set.of(), Map.of());
        }
        Method define = ClassLoader.class.getDeclaredMethod("defineClass", String.class, byte[].class, int.class, int.class, ProtectionDomain.class);
        define.setAccessible(true);
        String folder = "/crystall/" + version + "/";
        List<String> names;
        try (InputStream list = MetalAgent.class.getResourceAsStream(folder + "classes.txt")) {
            names = new String(list.readAllBytes(), StandardCharsets.UTF_8).lines().toList();
        }
        for (String name : names) {
            try (InputStream in = MetalAgent.class.getResourceAsStream(folder + name + ".bin")) {
                byte[] b = in.readAllBytes();
                define.invoke(loader, name, b, 0, b.length, domain);
            }
        }
    }
}
