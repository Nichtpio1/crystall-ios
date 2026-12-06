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
        }
        return transformeredByteCode;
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
        int found = -1;
        for (int i = 0; i + MACOS_CLINIT.length <= in.length; i++) {
            boolean match = true;
            for (int j = 0; j < MACOS_CLINIT.length; j++) {
                if (MACOS_CLINIT[j] != -1 && (in[i + j] & 0xFF) != MACOS_CLINIT[j]) {
                    match = false;
                    break;
                }
            }
            if (match) {
                if (found != -1) {
                    System.out.println("PatchJNAAgent: MacosUtil looks different, left unchanged");
                    return null;
                }
                found = i;
            }
        }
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
