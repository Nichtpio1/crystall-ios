package net.crystall.metal.shaders;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * A C preprocessor for shaders and shaders.properties. The rest of the shader pack code then sees plain
 * GLSL: no macros, no switched off parts and no comments (their contents are kept aside, packs put settings there).
 */
public final class Preprocessor {
    private record Macro(List<String> params, String body) {
    }

    private record Region(boolean parentActive, boolean active, boolean taken) {
    }

    private final Map<String, Macro> macros = new HashMap<>();
    private final StringBuilder comments = new StringBuilder();
    private final List<String> extensions = new ArrayList<>();
    private int version = 120;
    private final boolean properties;

    /** @param properties keep lines as they are (no comments, no macros in the text), only follow the conditions */
    public Preprocessor(boolean properties) {
        this.properties = properties;
    }

    public void define(String name, String value) {
        this.macros.put(name, new Macro(null, value));
    }

    public String comments() {
        return this.comments.toString();
    }

    public int version() {
        return this.version;
    }

    public boolean defined(String name) {
        return this.macros.containsKey(name);
    }

    public String run(String source) {
        StringBuilder out = new StringBuilder(source.length());
        ArrayDeque<Region> regions = new ArrayDeque<>();
        boolean active = true;
        boolean inComment = false;
        String[] lines = source.replace("\r", "").split("\n", -1);
        StringBuilder pending = null;
        for (int n = 0; n < lines.length; n++) {
            String raw = lines[n];
            // Only a \ right before the end of its own line continues it: a comment may end in several, before an empty line
            boolean more = raw.endsWith("\\");
            while (!this.properties && more && n + 1 < lines.length) {
                more = lines[++n].endsWith("\\");
                raw = raw.substring(0, raw.length() - 1) + lines[n];
            }
            String line = raw;
            if (!this.properties) {
                StringBuilder code = new StringBuilder(raw.length());
                StringBuilder comment = new StringBuilder();
                int i = 0;
                while (i < raw.length()) {
                    if (inComment) {
                        int e = raw.indexOf("*/", i);
                        if (e < 0) {
                            comment.append(raw, i, raw.length());
                            i = raw.length();
                        } else {
                            comment.append(raw, i, e);
                            i = e + 2;
                            inComment = false;
                            code.append(' ');
                        }
                    } else if (raw.startsWith("//", i)) {
                        comment.append(raw, i, raw.length()); // with its slashes: a setting behind them is switched off
                        i = raw.length();
                    } else if (raw.startsWith("/*", i)) {
                        inComment = true;
                        i += 2;
                    } else {
                        code.append(raw.charAt(i++));
                    }
                }
                if (active && !comment.isEmpty()) {
                    this.comments.append(comment).append('\n');
                }
                line = code.toString();
            }
            String t = line.strip();
            if (t.startsWith("#") && pending == null) {
                String d = t.substring(1).strip();
                int w = 0;
                while (w < d.length() && Character.isLetter(d.charAt(w))) {
                    w++;
                }
                String word = d.substring(0, w);
                String rest = d.substring(w).strip();
                switch (word) {
                    case "ifdef" -> {
                        boolean on = active && this.macros.containsKey(name(rest));
                        regions.push(new Region(active, on, on));
                        active = on;
                    }
                    case "ifndef" -> {
                        boolean on = active && !this.macros.containsKey(name(rest));
                        regions.push(new Region(active, on, on));
                        active = on;
                    }
                    case "if" -> {
                        boolean on = active && this.condition(rest);
                        regions.push(new Region(active, on, on));
                        active = on;
                    }
                    case "elif" -> {
                        if (!regions.isEmpty()) {
                            Region r = regions.pop();
                            boolean on = r.parentActive && !r.taken && this.condition(rest);
                            regions.push(new Region(r.parentActive, on, r.taken || on));
                            active = on;
                        }
                    }
                    case "else" -> {
                        if (!regions.isEmpty()) {
                            Region r = regions.pop();
                            boolean on = r.parentActive && !r.taken;
                            regions.push(new Region(r.parentActive, on, true));
                            active = on;
                        }
                    }
                    case "endif" -> {
                        if (!regions.isEmpty()) {
                            active = regions.pop().parentActive;
                        }
                    }
                    case "define" -> {
                        if (active) {
                            this.defineLine(rest);
                        }
                    }
                    case "undef" -> {
                        if (active) {
                            this.macros.remove(name(rest));
                        }
                    }
                    case "version" -> {
                        if (active) {
                            int e = 0;
                            while (e < rest.length() && Character.isDigit(rest.charAt(e))) {
                                e++;
                            }
                            if (e > 0) {
                                this.version = Integer.parseInt(rest.substring(0, e));
                            }
                        }
                    }
                    case "extension" -> {
                        if (active) {
                            this.extensions.add(rest);
                        }
                    }
                    case "error" -> {
                        if (active) {
                            throw new IllegalStateException("#error " + rest);
                        }
                    }
                    default -> {
                        // In a properties file "#" also starts a comment
                    }
                }
                if (!this.properties) {
                    out.append('\n');
                }
                continue;
            }
            if (!active) {
                continue;
            }
            if (this.properties) {
                out.append(line).append('\n');
                continue;
            }
            // The arguments of a macro may continue on the next lines
            String text = pending == null ? line : pending.append(' ').append(line).toString();
            if (this.unfinishedCall(text) && n + 1 < lines.length) {
                pending = pending == null ? new StringBuilder(line) : pending;
                continue;
            }
            pending = null;
            out.append(this.expand(text, new HashSet<>())).append('\n');
        }
        return out.toString();
    }

    private static String name(String s) {
        int e = 0;
        while (e < s.length() && (Character.isLetterOrDigit(s.charAt(e)) || s.charAt(e) == '_')) {
            e++;
        }
        return s.substring(0, e);
    }

    private void defineLine(String s) {
        String name = name(s);
        if (name.isEmpty()) {
            return;
        }
        String rest = s.substring(name.length());
        if (rest.startsWith("(")) {
            int e = rest.indexOf(')');
            if (e < 0) {
                return;
            }
            List<String> params = new ArrayList<>();
            for (String p : rest.substring(1, e).split(",")) {
                if (!p.isBlank()) {
                    params.add(p.strip());
                }
            }
            this.macros.put(name, new Macro(params, rest.substring(e + 1).strip()));
        } else {
            this.macros.put(name, new Macro(null, rest.strip()));
        }
    }

    private boolean unfinishedCall(String text) {
        int i = 0;
        while (i < text.length()) {
            char c = text.charAt(i);
            if (Character.isLetter(c) || c == '_') {
                String id = name(text.substring(i, Math.min(text.length(), i + 256)));
                i += id.length();
                Macro m = this.macros.get(id);
                if (m != null && m.params != null) {
                    int p = i;
                    while (p < text.length() && Character.isWhitespace(text.charAt(p))) {
                        p++;
                    }
                    if (p < text.length() && text.charAt(p) == '(' && close(text, p) < 0) {
                        return true;
                    }
                }
            } else if (Character.isDigit(c)) {
                while (i < text.length() && (Character.isLetterOrDigit(text.charAt(i)) || text.charAt(i) == '.')) {
                    i++;
                }
            } else {
                i++;
            }
        }
        return false;
    }

    static int close(String s, int open) {
        int depth = 0;
        for (int i = open; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c == '(' || c == '[' || c == '{') {
                depth++;
            } else if (c == ')' || c == ']' || c == '}') {
                if (--depth == 0) {
                    return i;
                }
            }
        }
        return -1;
    }

    String expand(String text, Set<String> hidden) {
        StringBuilder out = null;
        int i = 0;
        int copied = 0;
        while (i < text.length()) {
            char c = text.charAt(i);
            if (Character.isDigit(c) || c == '.' && i + 1 < text.length() && Character.isDigit(text.charAt(i + 1))) {
                i++;
                while (i < text.length() && (Character.isLetterOrDigit(text.charAt(i)) || text.charAt(i) == '.' || text.charAt(i) == '_')) {
                    i++;
                }
                continue;
            }
            if (!Character.isLetter(c) && c != '_') {
                i++;
                continue;
            }
            int start = i;
            while (i < text.length() && (Character.isLetterOrDigit(text.charAt(i)) || text.charAt(i) == '_')) {
                i++;
            }
            String id = text.substring(start, i);
            Macro m = this.macros.get(id);
            if (m == null || hidden.contains(id)) {
                continue;
            }
            String body = m.body;
            int end = i;
            if (m.params != null) {
                int p = i;
                while (p < text.length() && Character.isWhitespace(text.charAt(p))) {
                    p++;
                }
                if (p >= text.length() || text.charAt(p) != '(') {
                    continue;
                }
                int e = close(text, p);
                if (e < 0) {
                    continue;
                }
                List<String> args = arguments(text.substring(p + 1, e));
                body = this.substitute(m, args, hidden);
                end = e + 1;
            } else {
                body = paste(body);
            }
            if (out == null) {
                out = new StringBuilder(text.length() + 64);
            }
            Set<String> h = new HashSet<>(hidden);
            h.add(id);
            out.append(text, copied, start).append(this.expand(body, h));
            copied = end;
            i = end;
        }
        return out == null ? text : out.append(text, copied, text.length()).toString();
    }

    private static List<String> arguments(String s) {
        List<String> args = new ArrayList<>();
        int depth = 0;
        int from = 0;
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c == '(' || c == '[' || c == '{') {
                depth++;
            } else if (c == ')' || c == ']' || c == '}') {
                depth--;
            } else if (c == ',' && depth == 0) {
                args.add(s.substring(from, i).strip());
                from = i + 1;
            }
        }
        args.add(s.substring(from).strip());
        return args;
    }

    private static String paste(String s) {
        return s.contains("##") ? s.replaceAll("\\s*##\\s*", "") : s;
    }

    private String substitute(Macro m, List<String> args, Set<String> hidden) {
        String s = m.body;
        StringBuilder out = new StringBuilder(s.length() + 32);
        int i = 0;
        while (i < s.length()) {
            char c = s.charAt(i);
            if (Character.isDigit(c)) {
                int b = i;
                while (i < s.length() && (Character.isLetterOrDigit(s.charAt(i)) || s.charAt(i) == '.')) {
                    i++;
                }
                out.append(s, b, i);
            } else if (Character.isLetter(c) || c == '_') {
                int b = i;
                while (i < s.length() && (Character.isLetterOrDigit(s.charAt(i)) || s.charAt(i) == '_')) {
                    i++;
                }
                String id = s.substring(b, i);
                int a = m.params.indexOf(id);
                if (a < 0) {
                    out.append(id);
                } else {
                    String arg = a < args.size() ? args.get(a) : "";
                    boolean pasted = s.substring(i).stripLeading().startsWith("##") || s.substring(0, b).stripTrailing().endsWith("##");
                    out.append(pasted ? arg : this.expand(arg, hidden));
                }
            } else {
                out.append(c);
                i++;
            }
        }
        return paste(out.toString());
    }

    // ---- conditions

    boolean condition(String s) {
        int c = s.indexOf("//");
        if (c >= 0) {
            s = s.substring(0, c);
        }
        StringBuilder b = new StringBuilder();
        int i = 0;
        while (i < s.length()) {
            if (s.startsWith("defined", i) && (i == 0 || !Character.isJavaIdentifierPart(s.charAt(i - 1)))
                && (i + 7 >= s.length() || !Character.isJavaIdentifierPart(s.charAt(i + 7)))) {
                i += 7;
                while (i < s.length() && (Character.isWhitespace(s.charAt(i)) || s.charAt(i) == '(')) {
                    i++;
                }
                String id = name(s.substring(i));
                i += id.length();
                while (i < s.length() && Character.isWhitespace(s.charAt(i))) {
                    i++;
                }
                if (i < s.length() && s.charAt(i) == ')') {
                    i++;
                }
                b.append(this.macros.containsKey(id) ? " 1 " : " 0 ");
            } else {
                b.append(s.charAt(i++));
            }
        }
        try {
            return new Condition(this.expand(b.toString(), new HashSet<>())).or() != 0;
        } catch (RuntimeException e) {
            return false;
        }
    }

    private static final class Condition {
        private final String s;
        private int p;

        Condition(String s) {
            this.s = s;
        }

        private boolean take(String op) {
            while (this.p < this.s.length() && Character.isWhitespace(this.s.charAt(this.p))) {
                this.p++;
            }
            if (!this.s.startsWith(op, this.p)) {
                return false;
            }
            this.p += op.length();
            return true;
        }

        double or() {
            double a = this.and();
            while (this.take("||")) {
                double b = this.and();
                a = a != 0 || b != 0 ? 1 : 0;
            }
            return a;
        }

        double and() {
            double a = this.equal();
            while (this.take("&&")) {
                double b = this.equal();
                a = a != 0 && b != 0 ? 1 : 0;
            }
            return a;
        }

        double equal() {
            double a = this.compare();
            while (true) {
                if (this.take("==")) {
                    a = a == this.compare() ? 1 : 0;
                } else if (this.take("!=")) {
                    a = a != this.compare() ? 1 : 0;
                } else {
                    return a;
                }
            }
        }

        double compare() {
            double a = this.sum();
            while (true) {
                if (this.take("<=")) {
                    a = a <= this.sum() ? 1 : 0;
                } else if (this.take(">=")) {
                    a = a >= this.sum() ? 1 : 0;
                } else if (this.take("<")) {
                    a = a < this.sum() ? 1 : 0;
                } else if (this.take(">")) {
                    a = a > this.sum() ? 1 : 0;
                } else {
                    return a;
                }
            }
        }

        double sum() {
            double a = this.product();
            while (true) {
                if (this.take("+")) {
                    a += this.product();
                } else if (this.take("-")) {
                    a -= this.product();
                } else {
                    return a;
                }
            }
        }

        double product() {
            double a = this.unary();
            while (true) {
                if (this.take("*")) {
                    a *= this.unary();
                } else if (this.take("/")) {
                    double b = this.unary();
                    a = b == 0 ? 0 : a / b;
                } else if (this.take("%")) {
                    double b = this.unary();
                    a = b == 0 ? 0 : a % b;
                } else {
                    return a;
                }
            }
        }

        double unary() {
            if (!this.s.startsWith("!=", this.p) && this.take("!")) {
                return this.unary() == 0 ? 1 : 0;
            }
            if (this.take("-")) {
                return -this.unary();
            }
            if (this.take("+")) {
                return this.unary();
            }
            if (this.take("(")) {
                double a = this.or();
                this.take(")");
                return a;
            }
            int b = this.p;
            while (this.p < this.s.length() && (Character.isLetterOrDigit(this.s.charAt(this.p)) || this.s.charAt(this.p) == '.' || this.s.charAt(this.p) == '_')) {
                this.p++;
            }
            String t = this.s.substring(b, this.p);
            if (t.isEmpty()) {
                throw new IllegalArgumentException("Unexpected end");
            }
            if (!Character.isDigit(t.charAt(0)) && t.charAt(0) != '.') {
                return t.equals("true") ? 1 : 0;
            }
            if (t.startsWith("0x") || t.startsWith("0X")) {
                return Long.parseLong(t.substring(2).replaceAll("[uUlL]+$", ""), 16);
            }
            return Double.parseDouble(t.replaceAll("[uUlLfF]+$", ""));
        }
    }
}
