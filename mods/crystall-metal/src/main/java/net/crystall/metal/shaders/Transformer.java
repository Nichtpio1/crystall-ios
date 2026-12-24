package net.crystall.metal.shaders;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Turns the shaders of a pack (written for OpenGL 2 to 4 and OptiFine's or Iris' variables) into shaders
 * for this renderer: vertices come in Minecraft's own formats, all plain uniforms live in one shared
 * block, and what a program writes goes to numbered attachments.
 */
public final class Transformer {
    /** What a program draws; decides where positions, colors and matrices come from. */
    public enum Kind {
        TERRAIN, ENTITY, LINES, FULLSCREEN
    }

    /** A shader after preprocessing. */
    public record Source(String code, String comments, int version) {
    }

    /** Vertex attributes that exist in the format being drawn. */
    public record Vertices(Set<String> attributes, int stride, Map<String, Integer> offsets, boolean quads) {
    }

    public static final class Result {
        public String vertex;
        public String fragment;
        /** Of a compute shader: its text, with the mark for the uniform block */
        public String compute;
        /** Draw buffer index of every output of the fragment shader, in the order of the text marks. */
        public final List<Integer> outputs = new ArrayList<>();
        public final Map<String, String> samplers = new LinkedHashMap<>();
    }

    private record Var(String qualifiers, String type, String name, String array, String init, int location) {
    }

    private static final Pattern WORD = Pattern.compile("[A-Za-z_]\\w*");
    private static final Set<String> QUALIFIERS = Set.of(
        "flat", "smooth", "noperspective", "centroid", "invariant", "highp", "mediump", "lowp", "const", "in", "out", "varying", "attribute", "uniform",
        "precise", "sample", "readonly", "writeonly", "coherent", "volatile", "restrict", "shared", "buffer"
    );

    private static final Map<String, String> RENAMED = new HashMap<>();

    static {
        for (String s : new String[]{"2D", "3D", "Cube", "1D"}) {
            RENAMED.put("texture" + s, "texture");
            RENAMED.put("texture" + s + "Lod", "textureLod");
            RENAMED.put("texture" + s + "LodEXT", "textureLod");
            RENAMED.put("texture" + s + "Grad", "textureGrad");
            RENAMED.put("texture" + s + "GradARB", "textureGrad");
            RENAMED.put("texture" + s + "GradEXT", "textureGrad");
            RENAMED.put("texture" + s + "Proj", "textureProj");
            RENAMED.put("texture" + s + "ProjLod", "textureProjLod");
            RENAMED.put("texture" + s + "Offset", "textureOffset");
            RENAMED.put("texelFetch" + s, "texelFetch");
        }
        RENAMED.put("shadow2D", "cm_shadow2D");
        RENAMED.put("shadow2DLod", "cm_shadow2DLod");
        RENAMED.put("shadow2DProj", "cm_shadow2DProj");
        RENAMED.put("sample", "cm_sample");
        RENAMED.put("ftransform", "cm_ftransform");
        RENAMED.put("gl_Vertex", "cm_Vertex");
        RENAMED.put("gl_Normal", "cm_Normal");
        RENAMED.put("gl_MultiTexCoord0", "cm_Tex0");
        RENAMED.put("gl_MultiTexCoord1", "cm_Tex1");
        RENAMED.put("gl_MultiTexCoord2", "cm_Tex1");
        for (int i = 3; i < 8; i++) {
            RENAMED.put("gl_MultiTexCoord" + i, "cm_TexNone");
        }
        for (String s : new String[]{"ModelViewMatrix", "ProjectionMatrix", "ModelViewProjectionMatrix", "NormalMatrix", "TextureMatrix",
            "ModelViewMatrixInverse", "ProjectionMatrixInverse", "ModelViewProjectionMatrixInverse", "Fog", "TexCoord", "FrontColor", "BackColor",
            "FogFragCoord"}) {
            RENAMED.put("gl_" + s, "cm_" + s);
        }
        // Names that mean the same picture
        RENAMED.put("tex", "gtexture");
        RENAMED.put("gcolor", "colortex0");
        RENAMED.put("gdepth", "colortex1");
        RENAMED.put("gnormal", "colortex2");
        RENAMED.put("composite", "colortex3");
        for (int i = 1; i <= 4; i++) {
            RENAMED.put("gaux" + i, "colortex" + (i + 3));
        }
        RENAMED.put("gdepthtex", "depthtex0");
        RENAMED.put("shadowcolor", "shadowcolor0");
        // Ordinary names in GLSL, but reserved in Metal's language
        for (String s : ("new delete explicit friend mutable operator private protected register signed try catch throw typename virtual char wchar_t"
            + " xor and or bitand bitor compl decltype typeid alignas alignof nullptr constexpr length_squared distance_squared rint powr sincos median3 min3 max3 popcount rotate cospi sinpi tanpi auto kernel vertex fragment thread device constant"
            + " metal simd ushort uchar ulong size_t ptrdiff_t M_PI_F INFINITY NAN").split(" ")) {
            RENAMED.put(s, "cm_n_" + s);
        }
    }

    /** Uniforms that are really vertex data or matrices of the current draw. */
    private static final Map<String, String> CORE = Map.ofEntries(
        Map.entry("modelViewMatrix", "cm_ModelViewMatrix"),
        Map.entry("modelViewMatrixInverse", "cm_ModelViewMatrixInverse"),
        Map.entry("projectionMatrix", "cm_ProjectionMatrix"),
        Map.entry("projectionMatrixInverse", "cm_ProjectionMatrixInverse"),
        Map.entry("normalMatrix", "cm_NormalMatrix"),
        Map.entry("textureMatrix", "cm_TextureMat"),
        Map.entry("chunkOffset", "cm_ChunkOffset"),
        Map.entry("entityColor", "cm_EntityColor"),
        Map.entry("entityId", "cm_c_entityId"),
        Map.entry("blockEntityId", "cm_c_blockEntityId"),
        Map.entry("currentRenderedItemId", "cm_c_currentRenderedItemId"),
        Map.entry("instanceId", "cm_c_instanceId")
    );

    /** Attributes: the value, as a vec4 or something the declared type can be made from */
    private static final Map<String, String> ATTRIBUTES = Map.ofEntries(
        Map.entry("vaPosition", "cm_VaPosition"),
        Map.entry("vaColor", "cm_Color"),
        Map.entry("vaUV0", "cm_Tex0"),
        Map.entry("vaUV1", "cm_Overlay"),
        Map.entry("vaUV2", "cm_Light"),
        Map.entry("vaNormal", "cm_Normal"),
        Map.entry("mc_Entity", "cm_Block()"),
        Map.entry("mc_midTexCoord", "cm_MidTexCoord()"),
        Map.entry("at_tangent", "cm_Tangent()"),
        Map.entry("at_midBlock", "cm_MidBlock()"),
        Map.entry("at_velocity", "vec4(0.0)")
    );

    /** Real names, not just a 0: packs have variables of their own with these names. */
    private static final String ZEROS = "const int cm_c_entityId = 0, cm_c_blockEntityId = 0, cm_c_currentRenderedItemId = 0, cm_c_instanceId = 0;\n";

    private final UniformBlock block;

    public Transformer(UniformBlock block) {
        this.block = block;
    }

    // ---------------------------------------------------------------- one stage

    private final class Stage {
        final boolean vertex;
        final int version;
        final StringBuilder body = new StringBuilder();
        final StringBuilder macros = new StringBuilder();
        final Map<String, Var> ins = new LinkedHashMap<>();
        final Map<String, Var> outs = new LinkedHashMap<>();
        final Map<String, String> samplers = new LinkedHashMap<>();
        final Set<String> words = new HashSet<>();
        final Set<Integer> fragData = new HashSet<>();
        final Set<String> seen = new HashSet<>();
        /** The contents of the last layout(...), and the one with the size of a compute shader's groups */
        private String layout = "";
        String local = "layout(local_size_x = 1) in;\n";

        Stage(Source s, boolean vertex) {
            this.vertex = vertex;
            this.version = s.version;
            this.globals(this.rename(s.code));
            this.undeclared();
        }

        /** Some packs use the names of the game's own shaders without declaring them. */
        private void undeclared() {
            for (Map.Entry<String, String> e : CORE.entrySet()) {
                if (this.missing(e.getKey())) {
                    this.macros.append("#define ").append(e.getKey()).append(' ').append(e.getValue()).append('\n');
                    this.words.add(e.getValue());
                }
            }
            if (this.vertex) {
                String[] own = {"vec3 vaPosition", "vec4 vaColor", "vec2 vaUV0", "ivec2 vaUV1", "ivec2 vaUV2", "vec3 vaNormal"};
                for (String s : own) {
                    int i = s.indexOf(' ');
                    if (this.missing(s.substring(i + 1))) {
                        this.in(new Var("", s.substring(0, i), s.substring(i + 1), "", null, -1));
                    }
                }
            }
        }

        private boolean missing(String name) {
            return this.words.contains(name) && this.macros.indexOf("#define " + name + " ") < 0
                && !Pattern.compile("\\b(?!return\\b)[A-Za-z_]\\w*\\s+" + name + "\\b").matcher(this.body).find();
        }

        private String rename(String code) {
            StringBuilder out = new StringBuilder(code.length() + 256);
            Matcher m = WORD.matcher(code);
            int from = 0;
            while (m.find()) {
                int b = m.start();
                if (b > 0 && (Character.isDigit(code.charAt(b - 1)) || code.charAt(b - 1) == '.' && b > 1 && Character.isDigit(code.charAt(b - 2)))) {
                    continue; // the suffix of a number
                }
                String w = m.group();
                boolean member = b > 0 && code.charAt(b - 1) == '.';
                String n = w;
                if (member) {
                    n = w;
                } else if (w.equals("texture") || w.equals("tex")) {
                    int e = m.end();
                    while (e < code.length() && Character.isWhitespace(code.charAt(e))) {
                        e++;
                    }
                    n = e < code.length() && code.charAt(e) == '(' ? w : "gtexture";
                } else if (w.equals("main")) {
                    n = "cm_main";
                } else if (w.equals("gl_Color")) {
                    n = this.vertex ? "cm_Color" : "cm_FrontColor";
                } else if (w.equals("gl_FragColor") && !this.vertex) {
                    n = "cm_FragData0";
                    this.fragData.add(0);
                } else if (w.equals("gl_FragData") && !this.vertex) {
                    int o = code.indexOf('[', m.end());
                    int c = code.indexOf(']', m.end());
                    int i = Integer.parseInt(code.substring(o + 1, c).strip());
                    this.fragData.add(i);
                    out.append(code, from, b).append("cm_FragData").append(i);
                    from = c + 1;
                    m.region(from, code.length());
                    continue;
                } else if ((w.equals("buffer") || w.equals("shared") || w.equals("patch") || w.equals("precise")) && this.version < 400) {
                    n = "cm_" + w;
                } else {
                    n = RENAMED.getOrDefault(w, w);
                }
                this.words.add(n);
                if (n != w) {
                    out.append(code, from, b).append(n);
                    from = m.end();
                }
            }
            return out.append(code, from, code.length()).toString();
        }

        /** Walks over the declarations and functions at the top level. */
        private void globals(String code) {
            int i = 0;
            int from = 0;
            while (i < code.length()) {
                char c = code.charAt(i);
                if (c == '(' || c == '[') {
                    int e = Preprocessor.close(code, i);
                    i = e < 0 ? code.length() : e + 1;
                } else if (c == '{') {
                    int e = Preprocessor.close(code, i);
                    i = e < 0 ? code.length() : e + 1;
                    // A function ends here; a struct, a block or an initializer goes on to its ;
                    String head = code.substring(from, Math.min(i, code.length()));
                    int brace = head.indexOf('{');
                    String before = head.substring(0, brace).stripTrailing();
                    if (before.endsWith(")")) {
                        this.body.append(head);
                        from = i;
                    }
                } else if (c == ';') {
                    this.statement(code.substring(from, i).strip());
                    i++;
                    from = i;
                } else {
                    i++;
                }
            }
            this.body.append(code.substring(from));
        }

        private void statement(String s) {
            if (s.isEmpty()) {
                return;
            }
            int brace = s.indexOf('{');
            String rest = s;
            StringBuilder qualifiers = new StringBuilder();
            int location = -1;
            this.layout = "";
            while (true) {
                rest = rest.stripLeading();
                if (rest.startsWith("layout")) {
                    int o = rest.indexOf('(');
                    int e = Preprocessor.close(rest, o);
                    this.layout = rest.substring(o + 1, e).strip();
                    Matcher m = Pattern.compile("location\\s*=\\s*(\\d+)").matcher(rest.substring(o, e));
                    if (m.find()) {
                        location = Integer.parseInt(m.group(1));
                    }
                    rest = rest.substring(e + 1);
                    continue;
                }
                Matcher m = WORD.matcher(rest);
                if (m.lookingAt() && QUALIFIERS.contains(m.group())) {
                    qualifiers.append(m.group()).append(' ');
                    rest = rest.substring(m.end());
                    continue;
                }
                break;
            }
            String q = qualifiers.toString();
            if (q.contains("const") && rest.matches("(?s)int\\s+\\w+Format\\s*=.*")) {
                return; // a setting, not code
            }
            List<String> qs = List.of(q.split(" "));
            boolean uniform = qs.contains("uniform");
            boolean in = qs.contains("in") || qs.contains("attribute") || !this.vertex && qs.contains("varying");
            boolean out = qs.contains("out") || this.vertex && qs.contains("varying");
            if (brace >= 0 && s.indexOf('=') < 0 || !uniform && !in && !out) {
                if (qs.contains("invariant") && WORD.matcher(rest).replaceAll("").isBlank()) {
                    return;
                }
                // Structs come first, values passed between the stages can be made of them
                (rest.startsWith("struct") && brace >= 0 && s.indexOf('[') < 0 ? this.macros : this.body).append(s).append(";\n");
                return;
            }
            Matcher m = WORD.matcher(rest);
            if (!m.lookingAt()) {
                if (this.layout.contains("local_size")) {
                    this.local = "layout(" + this.layout + ") in;\n";
                }
                return;
            }
            String type = m.group();
            rest = rest.substring(m.end()).stripLeading();
            String typeArray = "";
            if (rest.startsWith("[")) {
                int e = Preprocessor.close(rest, 0);
                typeArray = rest.substring(0, e + 1);
                rest = rest.substring(e + 1);
            }
            for (String d : split(rest)) {
                String init = null;
                int eq = d.indexOf('=');
                if (eq >= 0) {
                    init = d.substring(eq + 1).strip();
                    d = d.substring(0, eq).strip();
                }
                String array = typeArray;
                int br = d.indexOf('[');
                if (br >= 0) {
                    array = d.substring(br) + typeArray;
                    d = d.substring(0, br).strip();
                }
                if (d.isEmpty()) {
                    continue;
                }
                Var v = new Var(q, type, d, array, init, location);
                if (uniform) {
                    this.uniform(v);
                } else if (in) {
                    this.in(v);
                } else {
                    this.outs.put(v.name, v);
                }
                if (location >= 0) {
                    location++;
                }
            }
        }

        private void uniform(Var v) {
            if (!this.seen.add(v.name)) {
                return;
            }
            if (v.type.contains("sampler") || v.type.contains("image")) {
                if (v.type.endsWith("Shadow")) {
                    // The same shadow map read with and without comparing needs two names
                    String hw = "cm_hw_" + v.name.replace("HW", "");
                    this.samplers.put(hw, v.type);
                    this.macros.append("#define ").append(v.name).append(' ').append(hw).append('\n');
                    this.body.append("uniform ").append(v.type).append(' ').append(hw).append(v.array).append(";\n");
                    return;
                }
                if (v.type.contains("image")) {
                    StringBuilder q = new StringBuilder();
                    for (String s : new String[]{"readonly", "writeonly", "coherent", "volatile", "restrict"}) {
                        if (List.of(v.qualifiers.split(" ")).contains(s)) {
                            q.append(s).append(' ');
                        }
                    }
                    this.samplers.put(v.name, v.type);
                    this.body.append(this.layout.isEmpty() ? "" : "layout(" + this.layout + ") ").append("uniform ").append(q).append(v.type).append(' ')
                        .append(v.name).append(v.array).append(";\n");
                    return;
                }
                if (v.type.endsWith("sampler3D")) {
                    // A pack may put a volume in the place of a buffer, and read the buffer itself in the next shader
                    String name = "cm_3d_" + v.name;
                    this.samplers.put(name, v.type);
                    this.macros.append("#define ").append(v.name).append(' ').append(name).append('\n');
                    this.body.append("uniform ").append(v.type).append(' ').append(name).append(";\n");
                    return;
                }
                this.samplers.put(v.name, v.type);
                this.body.append("uniform ").append(v.type).append(' ').append(v.name).append(v.array).append(";\n");
                return;
            }
            String core = CORE.get(v.name);
            if (core != null) {
                this.macros.append("#define ").append(v.name).append(' ').append(core).append('\n');
                this.words.add(core);
                return;
            }
            String member = Transformer.this.block.member(v.type, v.name, v.array);
            this.macros.append("#define ").append(v.name).append(' ').append(member).append('\n');
        }

        private void in(Var v) {
            if (!this.vertex) {
                this.ins.put(v.name, v);
                return;
            }
            String value = ATTRIBUTES.get(v.name);
            if (value == null) {
                this.body.append(v.type).append(' ').append(v.name).append(" = ").append(v.type).append("(0);\n");
                return;
            }
            this.words.add(value.replace("()", ""));
            this.macros.append("#define ").append(v.name).append(' ').append(v.type).append('(').append(value).append(")\n");
        }

        boolean uses(String word) {
            return this.words.contains(word);
        }
    }

    private static List<String> split(String s) {
        List<String> r = new ArrayList<>();
        int depth = 0;
        int from = 0;
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c == '(' || c == '[' || c == '{') {
                depth++;
            } else if (c == ')' || c == ']' || c == '}') {
                depth--;
            } else if (c == ',' && depth == 0) {
                r.add(s.substring(from, i).strip());
                from = i + 1;
            }
        }
        r.add(s.substring(from).strip());
        return r;
    }

    // ---------------------------------------------------------------- a program

    /**
     * @param alphaTest GLSL that keeps a point ("a" is the alpha of the first output), or null. Only for gl_FragData and gl_FragColor, as
     * with Iris: packs that name their outputs may keep anything in there. Photon keeps the light, and everything dark was gone
     * @param hand scale depth as OptiFine does for the hand
     */
    public Result transform(Source vs, Source fs, Kind kind, Vertices format, boolean shadow, boolean hand, String alphaTest) {
        Stage v = new Stage(vs, true);
        Stage f = new Stage(fs, false);
        Result r = new Result();
        r.samplers.putAll(v.samplers);
        r.samplers.putAll(f.samplers);

        StringBuilder vo = new StringBuilder();
        StringBuilder fi = new StringBuilder();
        for (Var o : v.outs.values()) {
            Var i = f.ins.get(o.name);
            String q = interpolation(i != null ? i : o);
            vo.append(q).append("out ").append(o.type).append(' ').append(o.name).append(o.array).append(";\n");
            if (i != null) {
                fi.append(q).append("in ").append(o.type).append(' ').append(o.name).append(o.array).append(";\n");
            }
        }
        for (Var i : f.ins.values()) {
            if (!v.outs.containsKey(i.name)) {
                fi.append(i.type).append(' ').append(i.name).append(i.array).append(i.array.isEmpty() ? " = " + i.type + "(0);\n" : ";\n");
            }
        }
        for (String s : new String[]{"cm_FrontColor", "cm_FogFragCoord"}) {
            if (v.uses(s) || f.uses(s)) {
                String t = s.equals("cm_FrontColor") ? "vec4 " : "float ";
                vo.append("out ").append(t).append(s).append(";\n");
                fi.append("in ").append(t).append(s).append(";\n");
            }
        }
        if (v.uses("cm_TexCoord") || f.uses("cm_TexCoord")) {
            vo.append("out vec4 cm_TexCoord[4];\n");
            fi.append("in vec4 cm_TexCoord[4];\n");
        }
        boolean overlay = f.uses("cm_EntityColor") || v.uses("cm_EntityColor");
        boolean hasOverlay = format != null && format.attributes.contains("UV1") && !shadow;
        if (overlay) {
            vo.append("flat out vec4 cm_EntityColor;\n");
            fi.append("flat in vec4 cm_EntityColor;\n");
            if (hasOverlay) {
                vo.append("uniform sampler2D cm_overlay;\n");
                r.samplers.put("cm_overlay", "sampler2D");
            }
        }

        StringBuilder fo = new StringBuilder();
        String first = null;
        if (f.outs.isEmpty()) {
            for (int i : f.fragData.stream().sorted().toList()) {
                fo.append("layout(location = @").append(i).append("@) out vec4 cm_FragData").append(i).append(";\n");
                r.outputs.add(i);
                if (i == 0) {
                    first = "cm_FragData0";
                }
            }
        } else {
            int next = 0;
            for (Var o : f.outs.values()) {
                int l = o.location >= 0 ? o.location : next;
                next = l + 1;
                fo.append("layout(location = @").append(l).append("@) out ").append(o.type).append(' ').append(o.name).append(";\n");
                r.outputs.add(l);
            }
        }

        r.vertex = this.vertexText(v, vo, kind, format, shadow, hand, overlay, hasOverlay);
        r.fragment = "#version 450 core\n@BLOCK@" + ZEROS + FRAGMENT_COMMON + f.macros + fi + fo + f.body
            + "\nvoid main() {\n    cm_main();\n"
            + (alphaTest != null && first != null ? "    { float a = " + first + ".a; if (!(" + alphaTest + ")) discard; }\n" : "")
            + "}\n";
        return r;
    }

    public Result transform(Source compute) {
        Stage c = new Stage(compute, false);
        Result r = new Result();
        r.samplers.putAll(c.samplers);
        r.compute = "#version 450 core\n@BLOCK@" + ZEROS + FRAGMENT_COMMON + c.macros + c.local + c.body + "\nvoid main() {\n    cm_main();\n}\n";
        return r;
    }

    private static String interpolation(Var v) {
        StringBuilder q = new StringBuilder();
        for (String s : new String[]{"flat", "noperspective", "centroid"}) {
            if (List.of(v.qualifiers.split(" ")).contains(s)) {
                q.append(s).append(' ');
            }
        }
        if (q.isEmpty() && (v.type.startsWith("i") || v.type.startsWith("u"))) {
            q.append("flat ");
        }
        return q.toString();
    }

    public String assemble(Result r) {
        return clashes(r.compute).replace("@BLOCK@", this.block.glsl());
    }

    /** Puts the final attachment numbers and the uniform block in. Outputs without an attachment become plain variables. */
    public String[] assemble(Result r, java.util.function.IntUnaryOperator attachment) {
        String f = r.fragment;
        for (int o : r.outputs) {
            int a = attachment.applyAsInt(o);
            f = a < 0 ? f.replace("layout(location = @" + o + "@) out ", "") : f.replace("@" + o + "@", String.valueOf(a));
        }
        String b = this.block.glsl();
        return new String[]{clashes(r.vertex).replace("@BLOCK@", b), clashes(f).replace("@BLOCK@", b)};
    }

    // ---------------------------------------------------------------- the text around a pack's code

    private static final String SHADOW_FUNCTIONS = """
        vec4 cm_shadow2D(sampler2DShadow s, vec3 c) { return vec4(texture(s, c)); }
        vec4 cm_shadow2DLod(sampler2DShadow s, vec3 c, float l) { return vec4(textureLod(s, c, l)); }
        vec4 cm_shadow2DProj(sampler2DShadow s, vec4 c) { return vec4(textureProj(s, c)); }
        struct cm_FogParameters { vec4 color; float density; float start; float end; float scale; };
        #define cm_Fog cm_FogParameters(vec4(cm_u_fogColor, 1.0), cm_u_fogDensity, cm_u_fogStart, cm_u_fogEnd, 1.0 / max(cm_u_fogEnd - cm_u_fogStart, 0.001))
        """;

    private static final String FRAGMENT_COMMON = SHADOW_FUNCTIONS + """
        #define cm_ModelViewMatrix cm_u_gbufferModelView
        #define cm_ModelViewMatrixInverse cm_u_gbufferModelViewInverse
        #define cm_ProjectionMatrix cm_u_gbufferProjection
        #define cm_ProjectionMatrixInverse cm_u_gbufferProjectionInverse
        #define cm_ModelViewProjectionMatrix (cm_u_gbufferProjection * cm_u_gbufferModelView)
        #define cm_NormalMatrix mat3(cm_u_gbufferModelView)
        """;

    private String vertexText(Stage v, StringBuilder outs, Kind kind, Vertices format, boolean shadow, boolean hand, boolean overlay, boolean hasOverlay) {
        //#part start
        StringBuilder s = new StringBuilder("#version 450 core\n@BLOCK@" + ZEROS).append(SHADOW_FUNCTIONS);
        //#end part
        boolean terrain = kind == Kind.TERRAIN;
        if (kind == Kind.FULLSCREEN) {
            s.append("""
                vec4 cm_Vertex;
                vec3 cm_VaPosition;
                const vec3 cm_Normal = vec3(0.0, 0.0, 1.0);
                const vec4 cm_Color = vec4(1.0);
                vec4 cm_Tex0;
                const vec4 cm_Tex1 = vec4(240.0, 240.0, 0.0, 1.0);
                const vec4 cm_TexNone = vec4(0.0, 0.0, 0.0, 1.0);
                const vec4 cm_Light = vec4(240.0, 240.0, 0.0, 1.0);
                const vec4 cm_Overlay = vec4(0.0, 10.0, 0.0, 1.0);
                const vec3 cm_ChunkOffset = vec3(0.0);
                const mat4 cm_ModelViewMatrix = mat4(1.0);
                const mat4 cm_ModelViewMatrixInverse = mat4(1.0);
                const mat4 cm_ProjectionMatrix = mat4(2.0, 0.0, 0.0, 0.0, 0.0, 2.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, -1.0, -1.0, 0.0, 1.0);
                const mat4 cm_ProjectionMatrixInverse = mat4(0.5, 0.0, 0.0, 0.0, 0.0, 0.5, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.5, 0.5, 0.0, 1.0);
                const mat4 cm_ModelViewProjectionMatrix = cm_ProjectionMatrix;
                const mat3 cm_NormalMatrix = mat3(1.0);
                const mat4 cm_TextureMat = mat4(1.0);
                const mat4 cm_TextureMatrix[8] = mat4[8](mat4(1.0), mat4(1.0), mat4(1.0), mat4(1.0), mat4(1.0), mat4(1.0), mat4(1.0), mat4(1.0));
                vec4 cm_Block() { return vec4(-1.0, -1.0, 0.0, 1.0); }
                vec4 cm_MidTexCoord() { return vec4(0.5, 0.5, 0.0, 1.0); }
                vec4 cm_Tangent() { return vec4(1.0, 0.0, 0.0, 1.0); }
                vec4 cm_MidBlock() { return vec4(0.0); }
                void cm_setup() {
                    vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
                    cm_VaPosition = vec3(p, 0.0);
                    cm_Vertex = vec4(p, 0.0, 1.0);
                    cm_Tex0 = vec4(p, 0.0, 1.0);
                }
                """);
        } else {
            Set<String> a = format.attributes;
            s.append("in vec3 Position;\n");
            if (a.contains("Color")) {
                s.append("in vec4 Color;\n");
            }
            if (a.contains("UV0")) {
                s.append("in vec2 UV0;\n");
            }
            if (a.contains("UV1")) {
                s.append("in ivec2 UV1;\n");
            }
            if (a.contains("UV2")) {
                s.append("in ivec2 UV2;\n");
            }
            if (a.contains("Normal")) {
                s.append("in vec3 Normal;\n");
            }
            if (a.contains("LineWidth")) {
                s.append("in float LineWidth;\n");
            }
            //#part projection
            s.append("layout(std140) uniform Projection { mat4 cm_ProjMat; };\n");
            //#end part
            //#part blocks
            if (terrain) {
                s.append("""
                    layout(std140) uniform ChunkSection { mat4 cm_ViewMat; float cm_ChunkVisibility; ivec2 cm_TextureSize; ivec3 cm_ChunkPosition; };
                    layout(std140) uniform Globals { ivec3 cm_CameraBlockPos; vec3 cm_CameraOffset; };
                    #define cm_ChunkOffset (vec3(cm_ChunkPosition - cm_CameraBlockPos) + cm_CameraOffset)
                    const mat4 cm_TextureMat = mat4(1.0);
                    const vec4 cm_Tint = vec4(1.0);
                    """);
            } else {
                s.append("""
                    layout(std140) uniform DynamicTransforms { mat4 cm_ViewMat; vec4 cm_Tint; vec3 cm_ModelOffset; mat4 cm_TextureMat; };
                    #define cm_ChunkOffset cm_ModelOffset
                    """);
            }
            //#end part
            s.append(shadow ? """
                #define cm_ModelViewMatrix cm_u_shadowModelView
                #define cm_ModelViewMatrixInverse cm_u_shadowModelViewInverse
                #define cm_ProjectionMatrix cm_u_shadowProjection
                #define cm_ProjectionMatrixInverse cm_u_shadowProjectionInverse
                """ : !hand ? """
                #define cm_ModelViewMatrix (cm_u_viewBobbing * cm_ViewMat)
                #define cm_ModelViewMatrixInverse inverse(cm_ModelViewMatrix)
                #define cm_ProjectionMatrix (cm_ProjMat * cm_u_viewBobbingInverse)
                #define cm_ProjectionMatrixInverse inverse(cm_ProjectionMatrix)
                """ : """
                #define cm_ModelViewMatrix cm_ViewMat
                #define cm_ModelViewMatrixInverse inverse(cm_ViewMat)
                #define cm_ProjectionMatrix cm_ProjMat
                #define cm_ProjectionMatrixInverse inverse(cm_ProjMat)
                """);
            s.append("#define cm_ModelViewProjectionMatrix ").append(shadow ? "(cm_ProjectionMatrix * cm_ModelViewMatrix)\n" : "(cm_ProjMat * cm_ViewMat)\n");
            s.append("""
                #define cm_NormalMatrix mat3(cm_ModelViewMatrix)
                vec3 cm_LineOffset = vec3(0.0);
                #define cm_VaPosition (Position + cm_LineOffset)
                """);
            s.append("#define cm_Vertex vec4(Position + cm_LineOffset").append(terrain ? " + cm_ChunkOffset" : "").append(", 1.0)\n");
            s.append("#define cm_Color ").append(a.contains("Color") ? "(Color * cm_Tint)" : "cm_Tint").append('\n');
            //#part normal
            s.append("#define cm_Normal ").append(a.contains("Normal") && kind != Kind.LINES ? "Normal" : "vec3(0.0, 1.0, 0.0)").append('\n');
            //#end part
            s.append("#define cm_Tex0 ").append(a.contains("UV0") ? "vec4(UV0, 0.0, 1.0)" : "vec4(0.5, 0.5, 0.0, 1.0)").append('\n');
            // The upper halves of the light values of terrain carry the block id (see SectionBuilderMixin)
            s.append("#define cm_Light ").append(a.contains("UV2") ? "vec4(vec2(UV2 & 255), 0.0, 1.0)" : "vec4(240.0, 240.0, 0.0, 1.0)").append('\n');
            s.append("#define cm_Tex1 cm_Light\n#define cm_TexNone vec4(0.0, 0.0, 0.0, 1.0)\n");
            s.append("#define cm_Overlay ").append(a.contains("UV1") ? "vec4(vec2(UV1), 0.0, 1.0)" : "vec4(0.0, 10.0, 0.0, 1.0)").append('\n');
            if (v.uses("cm_TextureMatrix")) {
                s.append("""
                    mat4 cm_TextureMatrixOf(int i) {
                        if (i == 0) return cm_TextureMat;
                        return mat4(0.00390625, 0.0, 0.0, 0.0, 0.0, 0.00390625, 0.0, 0.0, 0.0, 0.0, 0.00390625, 0.0, 0.03125, 0.03125, 0.03125, 1.0);
                    }
                    """);
            }
            // The surface of water has a second side for looking up from below. Minecraft gives it the same direction as the
            // upper side, Iris (and so the packs) the one it really has
            boolean under = terrain && format.quads && a.contains("UV0") && a.contains("Normal") && (v.uses("cm_Tangent") || v.uses("cm_MidTexCoord") || v.uses("cm_MidBlock"));
            if (under) {
                s.append("vec3 cm_SideNormal;\nvoid cm_sideNormal() { cm_SideNormal = cm_Normal; }\n#undef cm_Normal\n#define cm_Normal cm_SideNormal\n");
            }
            this.quadFunctions(s, v, format, terrain);
            s.append(under ? """
                void cm_setup() {
                    cm_sideNormal();
                    if (cm_SideNormal.y > 0.9 && cross(cm_quadPos(1) - cm_quadPos(0), cm_quadPos(2) - cm_quadPos(0)).y < 0.0) cm_SideNormal = -cm_SideNormal;
                }
                """ : "void cm_setup() {}\n");
        }
        s.append("vec4 cm_ftransform() { return cm_ModelViewProjectionMatrix * cm_Vertex; }\n");
        String body = v.body.toString();
        if (kind != Kind.FULLSCREEN && v.uses("cm_TextureMatrix")) {
            body = Pattern.compile("cm_TextureMatrix\\s*\\[([^\\]]*)\\]").matcher(body).replaceAll("cm_TextureMatrixOf($1)");
        }
        s.append(v.macros).append(outs).append(body).append("\nvoid main() {\n    cm_setup();\n");
        if (overlay) {
            s.append(hasOverlay
                ? "    { vec4 o = texelFetch(cm_overlay, min(UV1, textureSize(cm_overlay, 0) - 1), 0); cm_EntityColor = vec4(o.rgb, 1.0 - o.a); }\n"
                : "    cm_EntityColor = vec4(0.0);\n");
        }
        if (kind == Kind.LINES) {
            s.append("""
                    cm_LineOffset = Normal;
                    cm_main();
                    vec4 cm_e = gl_Position;
                    cm_LineOffset = vec3(0.0);
                    cm_main();
                    vec4 cm_b = gl_Position;
                    vec2 cm_size = vec2(cm_u_viewWidth, cm_u_viewHeight);
                    vec3 cm_n1 = cm_b.xyz / cm_b.w;
                    vec2 cm_d = normalize((cm_e.xy / cm_e.w - cm_n1.xy) * cm_size);
                    vec2 cm_o = vec2(-cm_d.y, cm_d.x) * %s / cm_size;
                    if (cm_o.x < 0.0) cm_o = -cm_o;
                    gl_Position = vec4((cm_n1 + vec3(gl_VertexID %% 2 == 0 ? cm_o : -cm_o, 0.0)) * cm_b.w, cm_b.w);
                """.formatted(format.attributes.contains("LineWidth") ? "LineWidth" : "2.0"));
        } else {
            s.append("    cm_main();\n");
        }
        if (hand) {
            s.append("    gl_Position.z *= 0.125;\n");
        }
        return s.append("}\n").toString();
    }

    /** Names of Metal's own that OpenGL leaves to the packs: outside of a function they would mean two things. */
    private static final Pattern CLASHES = Pattern.compile("\\b(bias|level|filter|coord|access|address|component)\\b");

    private static String clashes(String s) {
        return CLASHES.matcher(s).replaceAll("cm_n_$1");
    }

    //#part quads
    /** Middle of the sprite, tangent and middle of the block come from the other corners of the quad. */
    private void quadFunctions(StringBuilder s, Stage v, Vertices format, boolean terrain) {
        boolean mid = v.uses("cm_MidTexCoord");
        boolean tangent = v.uses("cm_Tangent");
        boolean block = v.uses("cm_MidBlock");
        s.append("vec4 cm_Block() { ").append(terrain
            ? "int id = ((UV2.x >> 8) & 255) | (((UV2.y >> 8) & 255) << 8); return vec4(float(id - 1), 0.0, 0.0, 1.0); }\n"
            : "return vec4(-1.0, -1.0, 0.0, 1.0); }\n");
        if (!(mid || tangent || block)) {
            return;
        }
        boolean quads = format.quads && format.attributes.contains("UV0");
        if (!quads) {
            s.append("""
                vec4 cm_MidTexCoord() { return cm_Tex0; }
                vec4 cm_Tangent() { return vec4(1.0, 0.0, 0.0, 1.0); }
                vec4 cm_MidBlock() { return vec4(0.0); }
                """);
            return;
        }
        int stride = format.stride / 4;
        int uv = format.offsets.get("UV0") / 4;
        s.append("layout(std430) readonly buffer CmVertices { float cm_v[]; };\n");
        s.append("vec3 cm_quadPos(int i) { int o = ((gl_VertexID & ~3) + i) * ").append(stride).append("; return vec3(cm_v[o], cm_v[o + 1], cm_v[o + 2]); }\n");
        s.append("vec2 cm_quadUv(int i) { int o = ((gl_VertexID & ~3) + i) * ").append(stride).append(" + ").append(uv).append("; return vec2(cm_v[o], cm_v[o + 1]); }\n");
        s.append("""
            vec4 cm_MidTexCoord() { return vec4((cm_quadUv(0) + cm_quadUv(1) + cm_quadUv(2) + cm_quadUv(3)) * 0.25, 0.0, 1.0); }
            vec4 cm_Tangent() {
                vec3 e1 = cm_quadPos(1) - cm_quadPos(0), e2 = cm_quadPos(2) - cm_quadPos(0);
                vec2 u0 = cm_quadUv(0), d1 = cm_quadUv(1) - u0, d2 = cm_quadUv(2) - u0;
                float d = d1.x * d2.y - d2.x * d1.y;
                float r = d == 0.0 ? 1.0 : 1.0 / d;
                vec3 t = (e1 * d2.y - e2 * d1.y) * r, b = (e2 * d1.x - e1 * d2.x) * r;
                float l = length(t);
                if (!(l > 0.0)) return vec4(1.0, 0.0, 0.0, 1.0);
                return vec4(t / l, dot(cross(t, cm_Normal), b) < 0.0 ? -1.0 : 1.0);
            }
            vec4 cm_MidBlock() {
                vec3 m = (cm_quadPos(0) + cm_quadPos(1) + cm_quadPos(2) + cm_quadPos(3)) * 0.25 - cm_Normal * 0.01;
                return vec4((floor(m) + 0.5 - Position) * 64.0, float(floatBitsToUint(cm_v[gl_VertexID * STRIDE + 7]) >> 24));
            }
            """.replace("STRIDE", Integer.toString(stride)));
    }
    //#end part
}
