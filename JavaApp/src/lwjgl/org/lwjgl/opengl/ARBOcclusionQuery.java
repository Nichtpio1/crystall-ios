package org.lwjgl.opengl;

import java.nio.*;
import org.lwjgl.PointerBuffer;

/** LWJGL 3's class with LWJGL 2's calls next to it: Minecraft up to 1.7.10 uses them. OpenGL 1.5 has the same functions without the ARB. */
public class ARBOcclusionQuery {
    public static final int
        GL_SAMPLES_PASSED_ARB = 35092,
        GL_QUERY_COUNTER_BITS_ARB = 34916,
        GL_CURRENT_QUERY_ARB = 34917,
        GL_QUERY_RESULT_ARB = 34918,
        GL_QUERY_RESULT_AVAILABLE_ARB = 34919;

    protected ARBOcclusionQuery() { throw new UnsupportedOperationException(); }

    public static void nglGenQueriesARB(int a, long b) { GL15.nglGenQueries(a, b); }
    public static void glGenQueriesARB(IntBuffer a) { GL15.glGenQueries(a); }
    public static int glGenQueriesARB() { return GL15.glGenQueries(); }
    public static void nglDeleteQueriesARB(int a, long b) { GL15.nglDeleteQueries(a, b); }
    public static void glDeleteQueriesARB(IntBuffer a) { GL15.glDeleteQueries(a); }
    public static void glDeleteQueriesARB(int a) { GL15.glDeleteQueries(a); }
    public static boolean glIsQueryARB(int a) { return GL15.glIsQuery(a); }
    public static void glBeginQueryARB(int a, int b) { GL15.glBeginQuery(a, b); }
    public static void glEndQueryARB(int a) { GL15.glEndQuery(a); }
    public static void nglGetQueryivARB(int a, int b, long c) { GL15.nglGetQueryiv(a, b, c); }
    public static void glGetQueryivARB(int a, int b, IntBuffer c) { GL15.glGetQueryiv(a, b, c); }
    public static int glGetQueryiARB(int a, int b) { return GL15.glGetQueryi(a, b); }
    public static void nglGetQueryObjectivARB(int a, int b, long c) { GL15.nglGetQueryObjectiv(a, b, c); }
    public static void glGetQueryObjectivARB(int a, int b, IntBuffer c) { GL15.glGetQueryObjectiv(a, b, c); }
    public static void glGetQueryObjectivARB(int a, int b, long c) { GL15.glGetQueryObjectiv(a, b, c); }
    public static int glGetQueryObjectiARB(int a, int b) { return GL15.glGetQueryObjecti(a, b); }
    public static void nglGetQueryObjectuivARB(int a, int b, long c) { GL15.nglGetQueryObjectuiv(a, b, c); }
    public static void glGetQueryObjectuivARB(int a, int b, IntBuffer c) { GL15.glGetQueryObjectuiv(a, b, c); }
    public static void glGetQueryObjectuivARB(int a, int b, long c) { GL15.glGetQueryObjectuiv(a, b, c); }
    public static int glGetQueryObjectuiARB(int a, int b) { return GL15.glGetQueryObjectui(a, b); }
    public static void glGenQueriesARB(int[] a) { GL15.glGenQueries(a); }
    public static void glDeleteQueriesARB(int[] a) { GL15.glDeleteQueries(a); }
    public static void glGetQueryivARB(int a, int b, int[] c) { GL15.glGetQueryiv(a, b, c); }
    public static void glGetQueryObjectivARB(int a, int b, int[] c) { GL15.glGetQueryObjectiv(a, b, c); }
    public static void glGetQueryObjectuivARB(int a, int b, int[] c) { GL15.glGetQueryObjectuiv(a, b, c); }

    // LWJGL 2
    public static void glGetQueryARB(int a, int b, IntBuffer c) { GL15.glGetQueryiv(a, b, c); }
    public static void glGetQueryObjectARB(int a, int b, IntBuffer c) { GL15.glGetQueryObjectiv(a, b, c); }
    public static void glGetQueryObjectuARB(int a, int b, IntBuffer c) { GL15.glGetQueryObjectuiv(a, b, c); }
}
