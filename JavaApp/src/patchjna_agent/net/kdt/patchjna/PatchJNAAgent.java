package net.kdt.patchjna;

import java.io.*;
import java.lang.instrument.ClassFileTransformer;
import java.lang.instrument.IllegalClassFormatException;
import java.lang.instrument.Instrumentation;
import java.lang.reflect.InvocationTargetException;
import java.security.ProtectionDomain;

public class PatchJNAAgent implements ClassFileTransformer {
    public byte[] transform(ClassLoader loader, String className, Class<?> classBeingRedefined,
    ProtectionDomain protectionDomain, byte[] classfileBuffer) throws IllegalClassFormatException {
        byte[] transformeredByteCode = classfileBuffer;
        if (className == null) {
            return null;
        }
        if (className.equals("com/sun/jna/Platform")) {
            System.out.println("PatchJNAAgent: Replacing class");
            try {
                InputStream inputStream = PatchJNAAgent.class.getClassLoader().getResourceAsStream("com/sun/jna/Platform.class.patch");
                transformeredByteCode = new byte[inputStream.available()];
                DataInputStream dataInputStream = new DataInputStream(inputStream);
                dataInputStream.readFully(transformeredByteCode);
            } catch (Exception e) {
                e.printStackTrace();
            }
        } else if (className.equals("com/mojang/blaze3d/platform/MacosUtil")) {
            return patchMacosUtil(classfileBuffer);
        } else if (loader == null && className.equals("java/lang/ProcessHandleImpl$Info")) {
            return patchProcessInfo(classfileBuffer);
        } else if (className.equals("imgui/ImFontAtlas")) {
            return patchImFontAtlas(classfileBuffer);
        } else if (className.equals("net/minecraft/client/resources/FolderResourcePack")) {
            return renameCall(classfileBuffer, "getCanonicalPath", "getAbsolutePath", "resources are found without asking for canonical paths");
        } else if (className.equals("net/minecraft/client/resources/FallbackResourceManager")) {
            return renameCall(classfileBuffer, "isDebugEnabled", "isTraceEnabled", "no stack trace is written for every opened resource");
        }
        return transformeredByteCode;
    }

    // What makes Minecraft 1.12.2 slow to load on new Java (Cleanroom runs on it), once or more for every single model
    // and texture:
    // - FolderResourcePack asks for the canonical path, also of what is inside the game's own jar
    //   ("file:/.../1.12.2.jar!/assets/..."), to tell upper from lower case on file systems that do not. Java 8
    //   remembered the answers, newer Java asks the system again each time, for every folder of a path that does not
    //   exist. iOS tells the cases apart itself, so the plain path does.
    // - FallbackResourceManager writes down a whole stack trace for every opened file when debug logging is on, and in
    //   Forge and Cleanroom it always is (logs/debug.log). It only serves to find files that were never closed.
    // Both are one call of a method without arguments: its name, a constant of the class, becomes that of another one.
    static byte[] renameCall(byte[] in, String was, String becomes, String message) {
        byte[] from = utf8Constant(was), to = utf8Constant(becomes);
        int[] pattern = new int[from.length];
        for (int i = 0; i < from.length; i++) pattern[i] = from[i];
        int found = findUnique(in, pattern);
        if (found == -1) {
            System.out.println("PatchJNAAgent: " + was + " is not where it should be, left unchanged");
            return null;
        }
        byte[] out = new byte[in.length - from.length + to.length];
        System.arraycopy(in, 0, out, 0, found);
        System.arraycopy(to, 0, out, found, to.length);
        System.arraycopy(in, found + from.length, out, found + to.length, in.length - found - from.length);
        System.out.println("PatchJNAAgent: " + message);
        return out;
    }

    // A name as it stands in a class file: the tag, two bytes of length, the letters
    private static byte[] utf8Constant(String name) {
        byte[] out = new byte[3 + name.length()];
        out[0] = 1;
        out[2] = (byte) name.length();
        for (int i = 0; i < name.length(); i++) out[3 + i] = (byte) name.charAt(i);
        return out;
    }

    // Finds the one place where pattern (-1 = any byte) occurs; -1 if it is missing or not unique.
    static int findUnique(byte[] in, int[] pattern) {
        int found = -1;
        for (int i = 0; i + pattern.length <= in.length; i++) {
            boolean match = true;
            for (int j = 0; j < pattern.length; j++) {
                if (pattern[j] != -1 && (in[i + j] & 0xFF) != pattern[j]) {
                    match = false;
                    break;
                }
            }
            if (match) {
                if (found != -1) {
                    return -1;
                }
                found = i;
            }
        }
        return found;
    }

    // ProcessHandle.current().info() asks the kernel for the process's command
    // line. The iOS sandbox refuses (EPERM), and the JDK's native info0 then
    // throws "RuntimeException: Operation not permitted" instead of returning an
    // empty Info as desktop Java does when it cannot tell. Mods that read e.g.
    // the game's start time for Discord presence crash on that while loading.
    //
    // ProcessHandleImpl.Info.info(long pid, long startTime) is
    //   aload 4; lload_0; invokevirtual info0(J)V; lload_2; aload 4; getfield startTime; lcmp ...
    // and the patch replaces the invokevirtual with pop2; pop; nop, so the Info
    // stays empty (every field unknown) and nothing asks the kernel any more.
    private static final int[] PROCESS_INFO_CALL = {
        0x19, 0x04,         // aload 4
        0x1E,               // lload_0
        0xB6, -1, -1,       // invokevirtual info0  <- becomes pop2; pop; nop
        0x20,               // lload_2
        0x19, 0x04,         // aload 4
        0xB4, -1, -1,       // getfield startTime
        0x94                // lcmp
    };
    private static final int PROCESS_INFO_CALL_OFFSET = 3;

    static byte[] patchProcessInfo(byte[] in) {
        int found = findUnique(in, PROCESS_INFO_CALL);
        if (found == -1) {
            System.out.println("PatchJNAAgent: ProcessHandle.Info looks different, left unchanged");
            return null;
        }
        byte[] out = in.clone();
        out[found + PROCESS_INFO_CALL_OFFSET] = 0x58;     // pop2 (the pid)
        out[found + PROCESS_INFO_CALL_OFFSET + 1] = 0x57; // pop  (the Info)
        out[found + PROCESS_INFO_CALL_OFFSET + 2] = 0x00; // nop
        System.out.println("PatchJNAAgent: ProcessHandle.info() returns empty info (blocked by the iOS sandbox)");
        return out;
    }

    // imgui-java (used by Anubis and other ImGui mods) hands a font's glyph
    // ranges to Dear ImGui as a pointer straight into the Java array. ImGui only
    // stores that pointer and reads it later, when the font atlas is built. If
    // the garbage collector moves the array in between (likely on iOS, where the
    // game loads resources on other threads at the same time), the build reads
    // garbage, the font ends up with no glyphs and is never set up, and the next
    // ImGui.newFrame() fails "font && font->IsLoaded()". imgui-java then calls
    // System.exit and the game closes.
    //
    // The overloads addFont...(X, float, ImFontConfig, short[]) all are
    //   new ImFont; dup; aload_0; aload_1; fload_2; aload_3; getfield ptr;
    //   aload 4; invokespecial n...; invokespecial ImFont.<init>; areturn
    // and the patch replaces "aload 4" (the ranges) with aconst_null; nop.
    // ImGui then uses its built-in Latin range (a static native array that
    // never moves). Letters outside it show as "?", but the game keeps running.
    private static final int[] IMGUI_ADD_FONT_RANGES = {
        0x59,               // dup
        0x2A, 0x2B, 0x24,   // aload_0; aload_1; fload_2
        0x2D,               // aload_3
        0xB4, -1, -1,       // getfield ImFontConfig.ptr
        0x19, 0x04,         // aload 4  <- becomes aconst_null; nop
        0xB7, -1, -1,       // invokespecial nAddFont...
        0xB7, -1, -1,       // invokespecial ImFont.<init>
        0xB0                // areturn
    };
    private static final int IMGUI_RANGES_OFFSET = 8;

    static byte[] patchImFontAtlas(byte[] in) {
        byte[] out = null;
        int count = 0;
        for (int i = 0; i + IMGUI_ADD_FONT_RANGES.length <= in.length; i++) {
            boolean match = true;
            for (int j = 0; j < IMGUI_ADD_FONT_RANGES.length; j++) {
                int want = IMGUI_ADD_FONT_RANGES[j];
                if (want != -1 && (in[i + j] & 0xFF) != want) {
                    match = false;
                    break;
                }
            }
            if (!match) continue;
            if (out == null) out = in.clone();
            out[i + IMGUI_RANGES_OFFSET] = 0x01;     // aconst_null
            out[i + IMGUI_RANGES_OFFSET + 1] = 0x00; // nop
            count++;
        }
        if (count == 0 || count > 8) {
            System.out.println("PatchJNAAgent: ImFontAtlas looks different, left unchanged");
            return null;
        }
        System.out.println("PatchJNAAgent: ImGui fonts use the built-in glyph range (" + count + " calls), so they always load");
        return out;
    }

    // Minecraft 26.x reports "Mac OS X" on iOS, so MacosUtil.IS_MACOS is true and
    // the game calls into AppKit through java-objc-bridge + JNA (e.g. to disable
    // the "Close Window" menu item). There is no AppKit here and JNA's native
    // part cannot load, so the window constructor crashes. Every MacosUtil method
    // is guarded by IS_MACOS, so turning that flag off skips all of them.
    //
    // Its static initializer is
    //   invokestatic Util.getPlatform; getstatic Util$OS.OSX; if_acmpne +7;
    //   iconst_1; goto +4; iconst_0; putstatic IS_MACOS
    // and the patch turns that iconst_1 into iconst_0. Nothing else changes, and
    // the class is left as it is if the code does not look exactly like that.
    private static final int[] MACOS_CLINIT = {
        0xB8, -1, -1,       // invokestatic Util.getPlatform
        0xB2, -1, -1,       // getstatic Util$OS.OSX
        0xA6, 0x00, 0x07,   // if_acmpne +7
        0x04,               // iconst_1   <- becomes iconst_0
        0xA7, 0x00, 0x04,   // goto +4
        0x03,               // iconst_0
        0xB3, -1, -1        // putstatic IS_MACOS
    };
    private static final int MACOS_TRUE_OFFSET = 9;

    static byte[] patchMacosUtil(byte[] in) {
        int found = findUnique(in, MACOS_CLINIT);
        if (found == -1) {
            System.out.println("PatchJNAAgent: MacosUtil looks different, left unchanged");
            return null;
        }
        byte[] out = in.clone();
        out[found + MACOS_TRUE_OFFSET] = 0x03;
        System.out.println("PatchJNAAgent: MacosUtil.IS_MACOS set to false (no AppKit on iOS)");
        return out;
    }

    public static void premain(String args, Instrumentation instrumentation) {
        System.out.println("PatchJNAAgent: premain called");
        instrumentation.addTransformer(new PatchJNAAgent());
    }
}
