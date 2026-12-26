package org.lwjgl.opengl;

import java.nio.*;
import org.lwjgl.PointerBuffer;

/** LWJGL 3's class with LWJGL 2's calls next to it: the shaders of OptiFine for 1.7.10 use both kinds. OpenGL 2.0 has the same functions without the ARB. */
public class ARBVertexShader {
    public static final int
        GL_VERTEX_SHADER_ARB = 35633,
        GL_MAX_VERTEX_UNIFORM_COMPONENTS_ARB = 35658,
        GL_MAX_VARYING_FLOATS_ARB = 35659,
        GL_MAX_VERTEX_ATTRIBS_ARB = 34921,
        GL_MAX_TEXTURE_IMAGE_UNITS_ARB = 34930,
        GL_MAX_VERTEX_TEXTURE_IMAGE_UNITS_ARB = 35660,
        GL_MAX_COMBINED_TEXTURE_IMAGE_UNITS_ARB = 35661,
        GL_MAX_TEXTURE_COORDS_ARB = 34929,
        GL_VERTEX_PROGRAM_POINT_SIZE_ARB = 34370,
        GL_VERTEX_PROGRAM_TWO_SIDE_ARB = 34371,
        GL_OBJECT_ACTIVE_ATTRIBUTES_ARB = 35721,
        GL_OBJECT_ACTIVE_ATTRIBUTE_MAX_LENGTH_ARB = 35722,
        GL_VERTEX_ATTRIB_ARRAY_ENABLED_ARB = 34338,
        GL_VERTEX_ATTRIB_ARRAY_SIZE_ARB = 34339,
        GL_VERTEX_ATTRIB_ARRAY_STRIDE_ARB = 34340,
        GL_VERTEX_ATTRIB_ARRAY_TYPE_ARB = 34341,
        GL_VERTEX_ATTRIB_ARRAY_NORMALIZED_ARB = 34922,
        GL_CURRENT_VERTEX_ATTRIB_ARB = 34342,
        GL_VERTEX_ATTRIB_ARRAY_POINTER_ARB = 34373,
        GL_FLOAT_VEC2_ARB = 35664,
        GL_FLOAT_VEC3_ARB = 35665,
        GL_FLOAT_VEC4_ARB = 35666,
        GL_FLOAT_MAT2_ARB = 35674,
        GL_FLOAT_MAT3_ARB = 35675,
        GL_FLOAT_MAT4_ARB = 35676;

    protected ARBVertexShader() { throw new UnsupportedOperationException(); }

    public static void glVertexAttrib1fARB(int a, float b) { GL20.glVertexAttrib1f(a, b); }
    public static void glVertexAttrib1sARB(int a, short b) { GL20.glVertexAttrib1s(a, b); }
    public static void glVertexAttrib1dARB(int a, double b) { GL20.glVertexAttrib1d(a, b); }
    public static void glVertexAttrib2fARB(int a, float b, float c) { GL20.glVertexAttrib2f(a, b, c); }
    public static void glVertexAttrib2sARB(int a, short b, short c) { GL20.glVertexAttrib2s(a, b, c); }
    public static void glVertexAttrib2dARB(int a, double b, double c) { GL20.glVertexAttrib2d(a, b, c); }
    public static void glVertexAttrib3fARB(int a, float b, float c, float d) { GL20.glVertexAttrib3f(a, b, c, d); }
    public static void glVertexAttrib3sARB(int a, short b, short c, short d) { GL20.glVertexAttrib3s(a, b, c, d); }
    public static void glVertexAttrib3dARB(int a, double b, double c, double d) { GL20.glVertexAttrib3d(a, b, c, d); }
    public static void glVertexAttrib4fARB(int a, float b, float c, float d, float e) { GL20.glVertexAttrib4f(a, b, c, d, e); }
    public static void glVertexAttrib4sARB(int a, short b, short c, short d, short e) { GL20.glVertexAttrib4s(a, b, c, d, e); }
    public static void glVertexAttrib4dARB(int a, double b, double c, double d, double e) { GL20.glVertexAttrib4d(a, b, c, d, e); }
    public static void glVertexAttrib4NubARB(int a, byte b, byte c, byte d, byte e) { GL20.glVertexAttrib4Nub(a, b, c, d, e); }
    public static void nglVertexAttrib1fvARB(int a, long b) { GL20.nglVertexAttrib1fv(a, b); }
    public static void glVertexAttrib1fvARB(int a, FloatBuffer b) { GL20.glVertexAttrib1fv(a, b); }
    public static void nglVertexAttrib1svARB(int a, long b) { GL20.nglVertexAttrib1sv(a, b); }
    public static void glVertexAttrib1svARB(int a, ShortBuffer b) { GL20.glVertexAttrib1sv(a, b); }
    public static void nglVertexAttrib1dvARB(int a, long b) { GL20.nglVertexAttrib1dv(a, b); }
    public static void glVertexAttrib1dvARB(int a, DoubleBuffer b) { GL20.glVertexAttrib1dv(a, b); }
    public static void nglVertexAttrib2fvARB(int a, long b) { GL20.nglVertexAttrib2fv(a, b); }
    public static void glVertexAttrib2fvARB(int a, FloatBuffer b) { GL20.glVertexAttrib2fv(a, b); }
    public static void nglVertexAttrib2svARB(int a, long b) { GL20.nglVertexAttrib2sv(a, b); }
    public static void glVertexAttrib2svARB(int a, ShortBuffer b) { GL20.glVertexAttrib2sv(a, b); }
    public static void nglVertexAttrib2dvARB(int a, long b) { GL20.nglVertexAttrib2dv(a, b); }
    public static void glVertexAttrib2dvARB(int a, DoubleBuffer b) { GL20.glVertexAttrib2dv(a, b); }
    public static void nglVertexAttrib3fvARB(int a, long b) { GL20.nglVertexAttrib3fv(a, b); }
    public static void glVertexAttrib3fvARB(int a, FloatBuffer b) { GL20.glVertexAttrib3fv(a, b); }
    public static void nglVertexAttrib3svARB(int a, long b) { GL20.nglVertexAttrib3sv(a, b); }
    public static void glVertexAttrib3svARB(int a, ShortBuffer b) { GL20.glVertexAttrib3sv(a, b); }
    public static void nglVertexAttrib3dvARB(int a, long b) { GL20.nglVertexAttrib3dv(a, b); }
    public static void glVertexAttrib3dvARB(int a, DoubleBuffer b) { GL20.glVertexAttrib3dv(a, b); }
    public static void nglVertexAttrib4fvARB(int a, long b) { GL20.nglVertexAttrib4fv(a, b); }
    public static void glVertexAttrib4fvARB(int a, FloatBuffer b) { GL20.glVertexAttrib4fv(a, b); }
    public static void nglVertexAttrib4svARB(int a, long b) { GL20.nglVertexAttrib4sv(a, b); }
    public static void glVertexAttrib4svARB(int a, ShortBuffer b) { GL20.glVertexAttrib4sv(a, b); }
    public static void nglVertexAttrib4dvARB(int a, long b) { GL20.nglVertexAttrib4dv(a, b); }
    public static void glVertexAttrib4dvARB(int a, DoubleBuffer b) { GL20.glVertexAttrib4dv(a, b); }
    public static void nglVertexAttrib4ivARB(int a, long b) { GL20.nglVertexAttrib4iv(a, b); }
    public static void glVertexAttrib4ivARB(int a, IntBuffer b) { GL20.glVertexAttrib4iv(a, b); }
    public static void nglVertexAttrib4bvARB(int a, long b) { GL20.nglVertexAttrib4bv(a, b); }
    public static void glVertexAttrib4bvARB(int a, ByteBuffer b) { GL20.glVertexAttrib4bv(a, b); }
    public static void nglVertexAttrib4ubvARB(int a, long b) { GL20.nglVertexAttrib4ubv(a, b); }
    public static void glVertexAttrib4ubvARB(int a, ByteBuffer b) { GL20.glVertexAttrib4ubv(a, b); }
    public static void nglVertexAttrib4usvARB(int a, long b) { GL20.nglVertexAttrib4usv(a, b); }
    public static void glVertexAttrib4usvARB(int a, ShortBuffer b) { GL20.glVertexAttrib4usv(a, b); }
    public static void nglVertexAttrib4uivARB(int a, long b) { GL20.nglVertexAttrib4uiv(a, b); }
    public static void glVertexAttrib4uivARB(int a, IntBuffer b) { GL20.glVertexAttrib4uiv(a, b); }
    public static void nglVertexAttrib4NbvARB(int a, long b) { GL20.nglVertexAttrib4Nbv(a, b); }
    public static void glVertexAttrib4NbvARB(int a, ByteBuffer b) { GL20.glVertexAttrib4Nbv(a, b); }
    public static void nglVertexAttrib4NsvARB(int a, long b) { GL20.nglVertexAttrib4Nsv(a, b); }
    public static void glVertexAttrib4NsvARB(int a, ShortBuffer b) { GL20.glVertexAttrib4Nsv(a, b); }
    public static void nglVertexAttrib4NivARB(int a, long b) { GL20.nglVertexAttrib4Niv(a, b); }
    public static void glVertexAttrib4NivARB(int a, IntBuffer b) { GL20.glVertexAttrib4Niv(a, b); }
    public static void nglVertexAttrib4NubvARB(int a, long b) { GL20.nglVertexAttrib4Nubv(a, b); }
    public static void glVertexAttrib4NubvARB(int a, ByteBuffer b) { GL20.glVertexAttrib4Nubv(a, b); }
    public static void nglVertexAttrib4NusvARB(int a, long b) { GL20.nglVertexAttrib4Nusv(a, b); }
    public static void glVertexAttrib4NusvARB(int a, ShortBuffer b) { GL20.glVertexAttrib4Nusv(a, b); }
    public static void nglVertexAttrib4NuivARB(int a, long b) { GL20.nglVertexAttrib4Nuiv(a, b); }
    public static void glVertexAttrib4NuivARB(int a, IntBuffer b) { GL20.glVertexAttrib4Nuiv(a, b); }
    public static void nglVertexAttribPointerARB(int a, int b, int c, boolean d, int e, long f) { GL20.nglVertexAttribPointer(a, b, c, d, e, f); }
    public static void glVertexAttribPointerARB(int a, int b, int c, boolean d, int e, ByteBuffer f) { GL20.glVertexAttribPointer(a, b, c, d, e, f); }
    public static void glVertexAttribPointerARB(int a, int b, int c, boolean d, int e, long f) { GL20.glVertexAttribPointer(a, b, c, d, e, f); }
    public static void glVertexAttribPointerARB(int a, int b, int c, boolean d, int e, ShortBuffer f) { GL20.glVertexAttribPointer(a, b, c, d, e, f); }
    public static void glVertexAttribPointerARB(int a, int b, int c, boolean d, int e, IntBuffer f) { GL20.glVertexAttribPointer(a, b, c, d, e, f); }
    public static void glVertexAttribPointerARB(int a, int b, int c, boolean d, int e, FloatBuffer f) { GL20.glVertexAttribPointer(a, b, c, d, e, f); }
    public static void glEnableVertexAttribArrayARB(int a) { GL20.glEnableVertexAttribArray(a); }
    public static void glDisableVertexAttribArrayARB(int a) { GL20.glDisableVertexAttribArray(a); }
    public static void nglBindAttribLocationARB(int a, int b, long c) { GL20.nglBindAttribLocation(a, b, c); }
    public static void glBindAttribLocationARB(int a, int b, ByteBuffer c) { GL20.glBindAttribLocation(a, b, c); }
    public static void glBindAttribLocationARB(int a, int b, CharSequence c) { GL20.glBindAttribLocation(a, b, c); }
    public static void nglGetActiveAttribARB(int a, int b, int c, long d, long e, long f, long g) { GL20.nglGetActiveAttrib(a, b, c, d, e, f, g); }
    public static void glGetActiveAttribARB(int a, int b, IntBuffer c, IntBuffer d, IntBuffer e, ByteBuffer f) { GL20.glGetActiveAttrib(a, b, c, d, e, f); }
    public static String glGetActiveAttribARB(int a, int b, int c, IntBuffer d, IntBuffer e) { return GL20.glGetActiveAttrib(a, b, c, d, e); }
    public static String glGetActiveAttribARB(int a, int b, IntBuffer c, IntBuffer d) { return GL20.glGetActiveAttrib(a, b, c, d); }
    public static int nglGetAttribLocationARB(int a, long b) { return GL20.nglGetAttribLocation(a, b); }
    public static int glGetAttribLocationARB(int a, ByteBuffer b) { return GL20.glGetAttribLocation(a, b); }
    public static int glGetAttribLocationARB(int a, CharSequence b) { return GL20.glGetAttribLocation(a, b); }
    public static void nglGetVertexAttribivARB(int a, int b, long c) { GL20.nglGetVertexAttribiv(a, b, c); }
    public static void glGetVertexAttribivARB(int a, int b, IntBuffer c) { GL20.glGetVertexAttribiv(a, b, c); }
    public static int glGetVertexAttribiARB(int a, int b) { return GL20.glGetVertexAttribi(a, b); }
    public static void nglGetVertexAttribfvARB(int a, int b, long c) { GL20.nglGetVertexAttribfv(a, b, c); }
    public static void glGetVertexAttribfvARB(int a, int b, FloatBuffer c) { GL20.glGetVertexAttribfv(a, b, c); }
    public static void nglGetVertexAttribdvARB(int a, int b, long c) { GL20.nglGetVertexAttribdv(a, b, c); }
    public static void glGetVertexAttribdvARB(int a, int b, DoubleBuffer c) { GL20.glGetVertexAttribdv(a, b, c); }
    public static void nglGetVertexAttribPointervARB(int a, int b, long c) { GL20.nglGetVertexAttribPointerv(a, b, c); }
    public static void glGetVertexAttribPointervARB(int a, int b, PointerBuffer c) { GL20.glGetVertexAttribPointerv(a, b, c); }
    public static long glGetVertexAttribPointerARB(int a, int b) { return GL20.glGetVertexAttribPointer(a, b); }
    public static void glVertexAttrib1fvARB(int a, float[] b) { GL20.glVertexAttrib1fv(a, b); }
    public static void glVertexAttrib1svARB(int a, short[] b) { GL20.glVertexAttrib1sv(a, b); }
    public static void glVertexAttrib1dvARB(int a, double[] b) { GL20.glVertexAttrib1dv(a, b); }
    public static void glVertexAttrib2fvARB(int a, float[] b) { GL20.glVertexAttrib2fv(a, b); }
    public static void glVertexAttrib2svARB(int a, short[] b) { GL20.glVertexAttrib2sv(a, b); }
    public static void glVertexAttrib2dvARB(int a, double[] b) { GL20.glVertexAttrib2dv(a, b); }
    public static void glVertexAttrib3fvARB(int a, float[] b) { GL20.glVertexAttrib3fv(a, b); }
    public static void glVertexAttrib3svARB(int a, short[] b) { GL20.glVertexAttrib3sv(a, b); }
    public static void glVertexAttrib3dvARB(int a, double[] b) { GL20.glVertexAttrib3dv(a, b); }
    public static void glVertexAttrib4fvARB(int a, float[] b) { GL20.glVertexAttrib4fv(a, b); }
    public static void glVertexAttrib4svARB(int a, short[] b) { GL20.glVertexAttrib4sv(a, b); }
    public static void glVertexAttrib4dvARB(int a, double[] b) { GL20.glVertexAttrib4dv(a, b); }
    public static void glVertexAttrib4ivARB(int a, int[] b) { GL20.glVertexAttrib4iv(a, b); }
    public static void glVertexAttrib4usvARB(int a, short[] b) { GL20.glVertexAttrib4usv(a, b); }
    public static void glVertexAttrib4uivARB(int a, int[] b) { GL20.glVertexAttrib4uiv(a, b); }
    public static void glVertexAttrib4NsvARB(int a, short[] b) { GL20.glVertexAttrib4Nsv(a, b); }
    public static void glVertexAttrib4NivARB(int a, int[] b) { GL20.glVertexAttrib4Niv(a, b); }
    public static void glVertexAttrib4NusvARB(int a, short[] b) { GL20.glVertexAttrib4Nusv(a, b); }
    public static void glVertexAttrib4NuivARB(int a, int[] b) { GL20.glVertexAttrib4Nuiv(a, b); }
    public static void glGetActiveAttribARB(int a, int b, int[] c, int[] d, int[] e, ByteBuffer f) { GL20.glGetActiveAttrib(a, b, c, d, e, f); }
    public static void glGetVertexAttribivARB(int a, int b, int[] c) { GL20.glGetVertexAttribiv(a, b, c); }
    public static void glGetVertexAttribfvARB(int a, int b, float[] c) { GL20.glGetVertexAttribfv(a, b, c); }
    public static void glGetVertexAttribdvARB(int a, int b, double[] c) { GL20.glGetVertexAttribdv(a, b, c); }

    // LWJGL 2
    public static void glVertexAttribPointerARB(int a, int b, boolean c, boolean d, int e, ByteBuffer f) { GL20.glVertexAttribPointer(a, b, c, d, e, f); }
    public static void glVertexAttribPointerARB(int a, int b, boolean c, boolean d, int e, ShortBuffer f) { GL20.glVertexAttribPointer(a, b, c, d, e, f); }
    public static void glVertexAttribPointerARB(int a, int b, boolean c, boolean d, int e, IntBuffer f) { GL20.glVertexAttribPointer(a, b, c, d, e, f); }
    public static void glVertexAttribPointerARB(int a, int b, boolean c, int d, FloatBuffer e) { GL20.glVertexAttribPointer(a, b, c, d, e); }
    public static String glGetActiveAttribARB(int a, int b, int c, IntBuffer d) { return GL20.glGetActiveAttrib(a, b, c, d); }
    public static void glGetVertexAttribARB(int a, int b, FloatBuffer c) { GL20.glGetVertexAttrib(a, b, c); }
    public static void glGetVertexAttribARB(int a, int b, DoubleBuffer c) { GL20.glGetVertexAttrib(a, b, c); }
    public static void glGetVertexAttribARB(int a, int b, IntBuffer c) { GL20.glGetVertexAttrib(a, b, c); }
}
