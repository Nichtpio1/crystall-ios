package net.crystall.metal.shaders;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** The formulas of "uniform.float.name = ..." in shaders.properties. Everything is a number or a few of them. */
public final class Expression {
    @FunctionalInterface
    public interface Names {
        /** The value of a uniform or variable, or null */
        double[] get(String name);
    }

    @FunctionalInterface
    private interface Node {
        double[] eval(Names names);
    }

    private final Node root;
    private final String s;
    private int p;
    /** The state of smooth() */
    private final Map<Integer, double[]> smooth = new HashMap<>();
    private int smooths;
    static double frameTime;

    public Expression(String source) {
        this.s = source;
        this.root = this.or();
        this.space();
        if (this.p < this.s.length()) {
            throw new IllegalArgumentException("Unexpected \"" + this.s.substring(this.p) + "\"");
        }
    }

    public double[] eval(Names names) {
        return this.root.eval(names);
    }

    private void space() {
        while (this.p < this.s.length() && Character.isWhitespace(this.s.charAt(this.p))) {
            this.p++;
        }
    }

    private boolean take(String t) {
        this.space();
        if (this.s.startsWith(t, this.p)) {
            this.p += t.length();
            return true;
        }
        return false;
    }

    private static double[] bool(boolean b) {
        return new double[]{b ? 1 : 0};
    }

    private interface Op {
        double of(double a, double b);
    }

    private static Node each(Node a, Node b, Op op) {
        return n -> {
            double[] x = a.eval(n);
            double[] y = b.eval(n);
            double[] r = new double[Math.max(x.length, y.length)];
            for (int i = 0; i < r.length; i++) {
                r[i] = op.of(x[Math.min(i, x.length - 1)], y[Math.min(i, y.length - 1)]);
            }
            return r;
        };
    }

    private Node or() {
        Node a = this.and();
        while (this.take("||")) {
            Node x = a;
            Node b = this.and();
            a = n -> bool(x.eval(n)[0] != 0 || b.eval(n)[0] != 0);
        }
        return a;
    }

    private Node and() {
        Node a = this.compare();
        while (this.take("&&")) {
            Node x = a;
            Node b = this.compare();
            a = n -> bool(x.eval(n)[0] != 0 && b.eval(n)[0] != 0);
        }
        return a;
    }

    private Node compare() {
        Node a = this.sum();
        while (true) {
            if (this.take("==")) {
                a = each(a, this.sum(), (x, y) -> x == y ? 1 : 0);
            } else if (this.take("!=")) {
                a = each(a, this.sum(), (x, y) -> x != y ? 1 : 0);
            } else if (this.take("<=")) {
                a = each(a, this.sum(), (x, y) -> x <= y ? 1 : 0);
            } else if (this.take(">=")) {
                a = each(a, this.sum(), (x, y) -> x >= y ? 1 : 0);
            } else if (this.take("<")) {
                a = each(a, this.sum(), (x, y) -> x < y ? 1 : 0);
            } else if (this.take(">")) {
                a = each(a, this.sum(), (x, y) -> x > y ? 1 : 0);
            } else {
                return a;
            }
        }
    }

    private Node sum() {
        Node a = this.product();
        while (true) {
            if (this.take("+")) {
                a = each(a, this.product(), Double::sum);
            } else if (this.take("-")) {
                a = each(a, this.product(), (x, y) -> x - y);
            } else {
                return a;
            }
        }
    }

    private Node product() {
        Node a = this.unary();
        while (true) {
            if (this.take("*")) {
                a = each(a, this.unary(), (x, y) -> x * y);
            } else if (this.take("/")) {
                a = each(a, this.unary(), (x, y) -> y == 0 ? 0 : x / y);
            } else if (this.take("%")) {
                a = each(a, this.unary(), (x, y) -> y == 0 ? 0 : x - y * Math.floor(x / y));
            } else {
                return a;
            }
        }
    }

    private Node unary() {
        this.space();
        if (this.take("-")) {
            Node a = this.unary();
            return each(a, a, (x, y) -> -x);
        }
        if (this.take("!")) {
            Node a = this.unary();
            return n -> bool(a.eval(n)[0] == 0);
        }
        Node a = this.primary();
        while (this.p < this.s.length() && this.s.charAt(this.p) == '.') {
            this.p++;
            int b = this.p;
            while (this.p < this.s.length() && Character.isLetterOrDigit(this.s.charAt(this.p))) {
                this.p++;
            }
            String part = this.s.substring(b, this.p);
            Node x = a;
            if (!part.isEmpty() && part.chars().allMatch(Character::isDigit)) {
                // gbufferModelView.1.2: one column of a matrix, one number of a column
                int at = Integer.parseInt(part);
                a = n -> {
                    double[] v = x.eval(n);
                    int size = v.length == 16 ? 4 : v.length == 9 ? 3 : 1;
                    double[] r = new double[size];
                    for (int i = 0; i < size; i++) {
                        r[i] = at * size + i < v.length ? v[at * size + i] : 0;
                    }
                    return r;
                };
                continue;
            }
            int[] parts = part.chars().map(c -> "xyzw".indexOf(c) >= 0 ? "xyzw".indexOf(c) : Math.max(0, "rgba".indexOf(c))).toArray();
            a = n -> {
                double[] v = x.eval(n);
                double[] r = new double[parts.length];
                for (int i = 0; i < r.length; i++) {
                    r[i] = parts[i] < v.length ? v[parts[i]] : 0;
                }
                return r;
            };
        }
        return a;
    }

    private Node primary() {
        this.space();
        if (this.take("(")) {
            Node a = this.or();
            this.take(")");
            return a;
        }
        int b = this.p;
        while (this.p < this.s.length() && (Character.isLetterOrDigit(this.s.charAt(this.p)) || this.s.charAt(this.p) == '_'
            || this.s.charAt(this.p) == '.' && Character.isDigit(this.s.charAt(b)) || b == this.p && this.s.charAt(b) == '.')) {
            this.p++;
        }
        String t = this.s.substring(b, this.p);
        if (t.isEmpty()) {
            throw new IllegalArgumentException("Expected a value at \"" + this.s.substring(b) + "\"");
        }
        if (Character.isDigit(t.charAt(0)) || t.charAt(0) == '.') {
            double[] v = {Double.parseDouble(t.replaceAll("[fF]$", ""))};
            return n -> v;
        }
        if (this.take("(")) {
            List<Node> args = new ArrayList<>();
            if (!this.take(")")) {
                do {
                    args.add(this.or());
                } while (this.take(","));
                this.take(")");
            }
            return this.call(t, args);
        }
        return switch (t) {
            case "pi" -> n -> new double[]{Math.PI};
            case "true" -> n -> new double[]{1};
            case "false" -> n -> new double[]{0};
            default -> {
                double[] constant = constant(t);
                yield constant != null ? n -> constant : n -> {
                    double[] v = n.get(t);
                    return v == null ? new double[]{0} : v;
                };
            }
        };
    }

    private static double[] constant(String t) {
        int i = List.of("PPT_NONE", "PPT_RAIN", "PPT_SNOW").indexOf(t);
        if (i >= 0) {
            return new double[]{i};
        }
        if (t.startsWith("CAT_")) {
            return new double[]{List.of("NONE", "TAIGA", "EXTREME_HILLS", "JUNGLE", "MESA", "PLAINS", "SAVANNA", "ICY", "THE_END", "BEACH", "FOREST", "OCEAN",
                "DESERT", "RIVER", "SWAMP", "MUSHROOM", "NETHER", "UNDERGROUND", "MOUNTAIN").indexOf(t.substring(4))};
        }
        return t.startsWith("BIOME_") ? new double[]{Values.biomeId(t.substring(6))} : null;
    }

    private interface One {
        double of(double a);
    }

    private static Node one(List<Node> a, One f) {
        Node x = a.get(0);
        return n -> {
            double[] v = x.eval(n).clone();
            for (int i = 0; i < v.length; i++) {
                v[i] = f.of(v[i]);
            }
            return v;
        };
    }

    private Node call(String f, List<Node> a) {
        return switch (f) {
            case "sin" -> one(a, Math::sin);
            case "cos" -> one(a, Math::cos);
            case "tan" -> one(a, Math::tan);
            case "asin" -> one(a, Math::asin);
            case "acos" -> one(a, Math::acos);
            case "atan" -> a.size() > 1 ? each(a.get(0), a.get(1), Math::atan2) : one(a, Math::atan);
            case "atan2" -> each(a.get(0), a.get(1), Math::atan2);
            case "torad" -> one(a, Math::toRadians);
            case "todeg" -> one(a, Math::toDegrees);
            case "exp" -> one(a, Math::exp);
            case "exp2" -> one(a, x -> Math.pow(2, x));
            case "exp10" -> one(a, x -> Math.pow(10, x));
            case "log" -> a.size() > 1 ? each(a.get(0), a.get(1), (b, x) -> Math.log(x) / Math.log(b)) : one(a, Math::log);
            case "log2" -> one(a, x -> Math.log(x) / Math.log(2));
            case "log10" -> one(a, Math::log10);
            case "sqrt" -> one(a, Math::sqrt);
            case "abs" -> one(a, Math::abs);
            case "signum", "sign" -> one(a, Math::signum);
            case "floor" -> one(a, Math::floor);
            case "ceil" -> one(a, Math::ceil);
            case "round" -> one(a, Math::rint);
            case "frac", "fract" -> one(a, x -> x - Math.floor(x));
            case "int" -> one(a, x -> (long) x);
            case "float" -> a.get(0);
            case "pow" -> each(a.get(0), a.get(1), Math::pow);
            case "fmod", "mod" -> each(a.get(0), a.get(1), (x, y) -> y == 0 ? 0 : x - y * Math.floor(x / y));
            case "min" -> a.stream().reduce((x, y) -> each(x, y, Math::min)).orElseThrow();
            case "max" -> a.stream().reduce((x, y) -> each(x, y, Math::max)).orElseThrow();
            case "clamp" -> each(each(a.get(0), a.get(1), Math::max), a.get(2), Math::min);
            case "random" -> n -> new double[]{Math.random()};
            case "edge" -> each(a.get(0), a.get(1), (e, x) -> x < e ? 0 : 1);
            case "mix" -> n -> {
                double[] x = a.get(0).eval(n).clone();
                double[] y = a.get(1).eval(n);
                double[] t = a.get(2).eval(n);
                for (int i = 0; i < x.length; i++) {
                    x[i] += (y[Math.min(i, y.length - 1)] - x[i]) * t[Math.min(i, t.length - 1)];
                }
                return x;
            };
            case "if" -> n -> {
                for (int i = 0; i + 1 < a.size(); i += 2) {
                    if (a.get(i).eval(n)[0] != 0) {
                        return a.get(i + 1).eval(n);
                    }
                }
                return a.get(a.size() - 1).eval(n);
            };
            case "in" -> n -> {
                double x = a.get(0).eval(n)[0];
                for (int i = 1; i < a.size(); i++) {
                    if (a.get(i).eval(n)[0] == x) {
                        return bool(true);
                    }
                }
                return bool(false);
            };
            case "between" -> n -> {
                double x = a.get(0).eval(n)[0];
                return bool(x >= a.get(1).eval(n)[0] && x <= a.get(2).eval(n)[0]);
            };
            case "equals" -> n -> bool(Math.abs(a.get(0).eval(n)[0] - a.get(1).eval(n)[0]) <= a.get(2).eval(n)[0]);
            case "not" -> n -> bool(a.get(0).eval(n)[0] == 0);
            case "vec2", "vec3", "vec4", "ivec2", "ivec3", "ivec4" -> n -> {
                double[] r = new double[f.charAt(f.length() - 1) - '0'];
                int k = 0;
                for (Node x : a) {
                    for (double d : x.eval(n)) {
                        if (k < r.length) {
                            r[k++] = d;
                        }
                    }
                }
                while (k > 0 && k < r.length) {
                    r[k] = r[k - 1];
                    k++;
                }
                return r;
            };
            case "smooth" -> {
                // smooth([id,] value [, time to rise [, time to fall]]), in seconds
                boolean id = a.size() == 4;
                List<Node> v = id ? a.subList(1, a.size()) : a;
                int slot = this.smooths++;
                yield n -> {
                    double[] want = v.get(0).eval(n);
                    double[] have = this.smooth.get(slot);
                    if (have == null) {
                        this.smooth.put(slot, want.clone());
                        return want;
                    }
                    double up = v.size() > 1 ? v.get(1).eval(n)[0] : 1;
                    double down = v.size() > 2 ? v.get(2).eval(n)[0] : up;
                    for (int i = 0; i < have.length; i++) {
                        double t = want[i] > have[i] ? up : down;
                        have[i] = t <= 0 ? want[i] : have[i] + (want[i] - have[i]) * (1 - Math.exp(-frameTime / t * Math.log(10)));
                    }
                    return have;
                };
            }
            default -> throw new IllegalArgumentException("Unknown function " + f);
        };
    }
}
