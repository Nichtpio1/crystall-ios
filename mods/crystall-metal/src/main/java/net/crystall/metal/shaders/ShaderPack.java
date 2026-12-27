package net.crystall.metal.shaders;

import java.io.Closeable;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.FileSystem;
import java.nio.file.FileSystems;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Stream;
import net.crystall.metal.CM;

/** The files of a shader pack (a zip or a folder), with its options applied. */
public final class ShaderPack implements Closeable {
    /** An option the player can change: "#define NAME value // [a b c]" or an on/off "#define NAME". */
    public record Option(String name, boolean toggle, String standard, List<String> values, String comment) {
    }

    private static final Pattern DEFINE = Pattern.compile("^(\\s*)(//)?(\\s*#\\s*define\\s+)(\\w+)([ \\t]+(\\S+))?[ \\t]*(//(.*))?$");
    private static final Pattern CONST = Pattern.compile("^(\\s*const\\s+(?:int|float|bool)\\s+)(\\w+)(\\s*=\\s*)([^;\\s]+)(\\s*;\\s*)(//(.*))?$");
    private static final Pattern INCLUDE = Pattern.compile("^\\s*#\\s*include\\s+[\"<]([^\">]+)[\">].*$");
    private static final Pattern CHOICES = Pattern.compile("\\[([^\\]]*)\\]");

    public final String name;
    private final FileSystem zip;
    private final Path root;
    private final Map<String, String> files = new HashMap<>();
    /** What the player changed */
    private final Map<String, String> changed = new TreeMap<>();
    public final Map<String, Option> options = new LinkedHashMap<>();
    public final Map<String, String> properties = new LinkedHashMap<>();
    public final Map<String, String> language = new HashMap<>();

    public ShaderPack(Path file, Map<String, String> changed) throws IOException {
        this.name = file.getFileName().toString();
        this.changed.putAll(changed);
        this.zip = Files.isDirectory(file) ? null : FileSystems.newFileSystem(file);
        Path base = this.zip == null ? file : this.zip.getPath("/");
        this.root = findRoot(base);
        this.scanOptions();
        String p = this.text("shaders.properties");
        if (p != null) {
            this.properties.putAll(this.readProperties(p, false));
        }
        String l = this.text("lang/en_us.lang");
        if (l == null) {
            l = this.text("lang/en_US.lang");
        }
        if (l != null) {
            for (String line : l.split("\n")) {
                int e = line.indexOf('=');
                if (e > 0) {
                    this.language.put(line.substring(0, e).strip(), line.substring(e + 1).strip());
                }
            }
        }
    }

    private static Path findRoot(Path base) throws IOException {
        if (Files.isDirectory(base.resolve("shaders"))) {
            return base.resolve("shaders");
        }
        try (Stream<Path> s = Files.list(base)) {
            for (Path p : s.toList()) {
                if (Files.isDirectory(p) && Files.isDirectory(p.resolve("shaders"))) {
                    return p.resolve("shaders");
                }
            }
        }
        throw new IOException("There is no \"shaders\" folder in it");
    }

    @Override
    public void close() throws IOException {
        if (this.zip != null) {
            this.zip.close();
        }
    }

    public boolean exists(String path) {
        return Files.exists(this.resolve(path));
    }

    private Path resolve(String path) {
        while (path.startsWith("/")) {
            path = path.substring(1);
        }
        return this.root.resolve(path).normalize();
    }

    public InputStream open(String path) throws IOException {
        return Files.newInputStream(this.resolve(path));
    }

    /** A file as it is, or null */
    private String text(String path) {
        return this.files.computeIfAbsent(path, k -> {
            Path p = this.resolve(k);
            if (!p.startsWith(this.root) || !Files.isRegularFile(p)) {
                return null;
            }
            try {
                return new String(Files.readAllBytes(p), StandardCharsets.UTF_8).replace("\r", "").replace("\uFEFF", "");
            } catch (IOException e) {
                CM.LOGGER.warn("Can't read {} of {}", k, this.name, e);
                return null;
            }
        });
    }

    // ---- options

    private void scanOptions() throws IOException {
        List<String> sources = new ArrayList<>();
        try (Stream<Path> s = Files.walk(this.root)) {
            for (Path p : s.toList()) {
                String n = p.toString();
                if (n.endsWith(".glsl") || n.endsWith(".fsh") || n.endsWith(".vsh") || n.endsWith(".csh") || n.endsWith(".gsh") || n.endsWith(".inc") || n.endsWith(".settings")) {
                    String t = this.text(this.root.relativize(p).toString().replace('\\', '/'));
                    if (t != null) {
                        sources.add(t);
                    }
                }
            }
        }
        // On/off options count only when something asks for them
        java.util.Set<String> asked = new java.util.HashSet<>();
        Pattern ask = Pattern.compile("(?m)^\\s*#\\s*(?:ifdef|ifndef)\\s+(\\w+)");
        Pattern defined = Pattern.compile("defined\\s*\\(?\\s*(\\w+)");
        for (String t : sources) {
            Matcher m = ask.matcher(t);
            while (m.find()) {
                asked.add(m.group(1));
            }
            m = defined.matcher(t);
            while (m.find()) {
                asked.add(m.group(1));
            }
        }
        for (String t : sources) {
            for (String line : t.split("\n")) {
                if (line.contains("define")) {
                    Matcher m = DEFINE.matcher(line);
                    if (m.matches()) {
                        this.addDefine(m, asked);
                    }
                } else if (line.contains("const") && line.contains("//")) {
                    Matcher m = CONST.matcher(line);
                    if (m.matches() && m.group(7) != null) {
                        Matcher c = CHOICES.matcher(m.group(7));
                        if (c.find()) {
                            this.options.putIfAbsent(m.group(2), new Option(m.group(2), false, m.group(4), List.of(c.group(1).strip().split("\\s+")), m.group(7)));
                        }
                    }
                }
            }
        }
    }

    private void addDefine(Matcher m, java.util.Set<String> asked) {
        String n = m.group(4);
        String value = m.group(6);
        String comment = m.group(8) == null ? "" : m.group(8);
        if (value == null || value.startsWith("//")) {
            if (asked.contains(n)) {
                this.options.putIfAbsent(n, new Option(n, true, m.group(2) == null ? "true" : "false", List.of("true", "false"), comment));
            }
        } else if (m.group(2) == null) {
            Matcher c = CHOICES.matcher(comment);
            if (c.find() && !c.group(1).isBlank()) {
                this.options.putIfAbsent(n, new Option(n, false, value, List.of(c.group(1).strip().split("\\s+")), comment));
            }
        }
    }

    public String value(String option) {
        Option o = this.options.get(option);
        return o == null ? null : this.changed.getOrDefault(option, o.standard);
    }

    /** Writes the player's choice into a line of the source. */
    private String apply(String line) {
        if (this.changed.isEmpty()) {
            return line;
        }
        if (line.contains("define")) {
            Matcher m = DEFINE.matcher(line);
            if (m.matches()) {
                String v = this.changed.get(m.group(4));
                Option o = this.options.get(m.group(4));
                if (v != null && o != null) {
                    if (o.toggle) {
                        return m.group(6) == null || m.group(6).startsWith("//") ? (v.equals("true") ? "" : "//") + "#define " + m.group(4) : line;
                    }
                    return m.group(2) == null ? "#define " + m.group(4) + " " + v : line;
                }
            }
        } else if (line.contains("const")) {
            Matcher m = CONST.matcher(line);
            if (m.matches() && this.changed.containsKey(m.group(2)) && this.options.containsKey(m.group(2))) {
                return m.group(1) + m.group(2) + m.group(3) + this.changed.get(m.group(2)) + ";";
            }
        }
        return line;
    }

    // ---- sources

    /** A source with everything it includes, or null when the pack does not have it. */
    public String source(String path) {
        if (this.text(path) == null) {
            return null;
        }
        StringBuilder out = new StringBuilder();
        this.append(path, out, 0);
        return out.toString();
    }

    private void append(String path, StringBuilder out, int depth) {
        String t = this.text(path);
        if (t == null || depth > 40) {
            CM.LOGGER.warn("Shader pack {}: {} is missing", this.name, path);
            return;
        }
        for (String line : t.split("\n", -1)) {
            Matcher m = line.contains("include") ? INCLUDE.matcher(line) : null;
            if (m != null && m.matches()) {
                String f = m.group(1);
                String target;
                if (f.startsWith("/")) {
                    target = f.substring(1);
                } else {
                    int s = path.lastIndexOf('/');
                    target = normalize((s < 0 ? "" : path.substring(0, s + 1)) + f);
                    if (this.text(target) == null) {
                        target = normalize(f);
                    }
                }
                this.append(target, out, depth + 1);
            } else {
                out.append(this.apply(line)).append('\n');
            }
        }
    }

    private static String normalize(String p) {
        ArrayList<String> parts = new ArrayList<>();
        for (String s : p.split("/")) {
            if (s.equals("..") && !parts.isEmpty()) {
                parts.remove(parts.size() - 1);
            } else if (!s.isEmpty() && !s.equals(".") && !s.equals("..")) {
                parts.add(s);
            }
        }
        return String.join("/", parts);
    }

    /** The symbols every pack may ask for. */
    public static void standardMacros(Preprocessor p) {
        p.define("MC_VERSION", "12111");
        p.define("MC_GL_VERSION", "460");
        p.define("MC_GLSL_VERSION", "460");
        p.define("MC_OS_MAC", "");
        p.define("MC_GL_VENDOR_OTHER", "");
        p.define("MC_GL_RENDERER_OTHER", "");
        p.define("MC_RENDER_QUALITY", "1.0");
        p.define("MC_SHADOW_QUALITY", "1.0");
        p.define("MC_HAND_DEPTH", "0.125");
        p.define("MC_MIPMAP_LEVEL", "4");
        p.define("MC_NORMAL_MAP", "");
        p.define("MC_SPECULAR_MAP", "");
        p.define("IS_IRIS", "");
        p.define("IRIS_VERSION", "11005");
        p.define("IS_CRYSTALL", "");
        p.define("CRYSTALL_LARGE", "");
        String[] stages = {"NONE", "SKY", "SUNSET", "CUSTOM_SKY", "SUN", "MOON", "STARS", "VOID", "TERRAIN_SOLID", "TERRAIN_CUTOUT_MIPPED", "TERRAIN_CUTOUT",
            "ENTITIES", "BLOCK_ENTITIES", "DESTROY", "OUTLINE", "DEBUG", "HAND_SOLID", "TERRAIN_TRANSLUCENT", "TRIPWIRE", "PARTICLES", "CLOUDS", "RAIN_SNOW",
            "WORLD_BORDER", "HAND_TRANSLUCENT"};
        for (int i = 0; i < stages.length; i++) {
            p.define("MC_RENDER_STAGE_" + stages[i], String.valueOf(i));
        }
        String[] biomes = {"NONE", "TAIGA", "EXTREME_HILLS", "JUNGLE", "MESA", "PLAINS", "SAVANNA", "ICY", "THE_END", "BEACH", "FOREST", "OCEAN", "DESERT", "RIVER",
            "SWAMP", "MUSHROOM", "NETHER", "UNDERGROUND", "MOUNTAIN"};
        for (int i = 0; i < biomes.length; i++) {
            p.define("CAT_" + biomes[i], String.valueOf(i));
        }
        p.define("PPT_NONE", "0");
        p.define("PPT_RAIN", "1");
        p.define("PPT_SNOW", "2");
    }

    /** An expression of on/off options: "SHADOWS && !FAST" */
    public boolean test(String expression) {
        Preprocessor p = new Preprocessor(true);
        standardMacros(p);
        p.define("true", "1");
        p.define("false", "0");
        for (Option o : this.options.values()) {
            String v = this.value(o.name);
            p.define(o.name, o.toggle ? v.equals("true") ? "1" : "0" : v);
        }
        return p.condition(expression);
    }

    public Transformer.Source shader(String path) {
        String s = this.source(path);
        if (s == null) {
            return null;
        }
        Preprocessor p = new Preprocessor(false);
        standardMacros(p);
        String code = p.run(s);
        return new Transformer.Source(code, p.comments(), p.version());
    }

    /** Properties files have conditions like shaders, with the pack's options as symbols. */
    public Map<String, String> readProperties(String text, boolean raw) {
        Preprocessor p = new Preprocessor(true);
        standardMacros(p);
        for (Option o : this.options.values()) {
            String v = this.value(o.name);
            if (!o.toggle) {
                p.define(o.name, v);
            } else if (v.equals("true")) {
                p.define(o.name, "");
            }
        }
        Map<String, String> r = new LinkedHashMap<>();
        for (String line : p.run(text.replaceAll("\\\\[ \\t]*\n", "")).split("\n")) {
            String t = line.strip();
            if (t.isEmpty() || t.startsWith("#") || t.startsWith("!")) {
                continue;
            }
            int e = t.indexOf('=');
            if (e > 0) {
                r.merge(t.substring(0, e).strip(), t.substring(e + 1).strip(), (a, b) -> raw ? a + " " + b : b);
            }
        }
        return r;
    }

    public Map<String, String> propertiesFile(String path) {
        String t = this.text(path);
        return t == null ? Map.of() : this.readProperties(t, true);
    }

    /** The folder with the programs of a dimension: "world0/" and so on, or "" */
    public String folder(String dimension) {
        for (Map.Entry<String, String> e : this.propertiesFile("dimension.properties").entrySet()) {
            if (e.getKey().startsWith("dimension.") && List.of(e.getValue().split("\\s+")).contains(dimension)) {
                return e.getKey().substring(10) + "/";
            }
        }
        for (Map.Entry<String, String> e : this.propertiesFile("dimension.properties").entrySet()) {
            if (e.getKey().startsWith("dimension.") && List.of(e.getValue().split("\\s+")).contains("*")) {
                return e.getKey().substring(10) + "/";
            }
        }
        String f = switch (dimension) {
            case "minecraft:the_nether" -> "world-1/";
            case "minecraft:the_end" -> "world1/";
            default -> "world0/";
        };
        return Files.isDirectory(this.resolve(f)) ? f : "";
    }
}
