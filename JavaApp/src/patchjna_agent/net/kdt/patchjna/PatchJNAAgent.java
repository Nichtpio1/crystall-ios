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
        }
        return transformeredByteCode;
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
