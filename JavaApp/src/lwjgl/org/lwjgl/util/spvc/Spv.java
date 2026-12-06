package org.lwjgl.util.spvc;

/** SPIR-V enums. Minecraft only uses compile-time constants from here, which javac inlines. */
public final class Spv {
    private Spv() {}

    public static final int SpvDecorationLocation = 30;
    public static final int SpvDecorationBinding = 33;
    public static final int SpvDecorationDescriptorSet = 34;
    public static final int SpvDecorationOffset = 35;
    public static final int SpvExecutionModelVertex = 0;
    public static final int SpvExecutionModelFragment = 4;
    public static final int SpvExecutionModelGLCompute = 5;
}
