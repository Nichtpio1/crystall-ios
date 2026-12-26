// Copyright (C) 2026 Nichtpino1. GPL-3.0-or-later, see LICENSE in the repository.
//
// The shaders are compiled for OpenGL, so every shader that works there compiles here too. What Vulkan does differently is
// changed in the finished SPIR-V: a few numbers of built-in values, and where everything is connected.
#include "shaders.h"

#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <map>
#include <set>
#include <shaderc/shaderc.h>

namespace cv {

enum Stage { VERTEX, FRAGMENT, COMPUTE };
static const char *const STAGES[] = {"vertex", "fragment", "compute"};

static std::string atLeast330(std::string s) {
    size_t v = s.find("#version");
    if (v == std::string::npos) return "#version 330\n" + s;
    size_t n = s.find_first_of("0123456789", v);
    if (n != std::string::npos && atoi(s.c_str() + n) < 330) {
        size_t e = s.find_first_not_of("0123456789", n);
        s.replace(n, e - n, "330");
    }
    return s;
}

// OpenGL's depth goes from -1 to 1, Vulkan's from 0 to 1: the shader's main gets a new name and a new one is put around it
static std::string wrap(std::string s, bool points) {
    bool found = false;
    for (size_t i = 0; (i = s.find("main", i)) != std::string::npos; i += 4) {
        size_t e = s.find_first_not_of(" \t\r\n", i + 4), b = s.find_last_not_of(" \t\r\n", i ? i - 1 : 0);
        if (e == std::string::npos || s[e] != '(' || b == std::string::npos || b < 3 || b == i - 1) continue;
        if (s.compare(b - 3, 4, "void")) continue;
        s.insert(i, "cmv_");
        i += 4;
        found = true;
    }
    if (!found) return s;
    s += "\nvoid main() {\n";
    if (points) s += "    gl_PointSize = 1.0;\n";
    return s + "    cmv_main();\n    gl_Position.z = (gl_Position.z + gl_Position.w) * 0.5;\n}\n";
}

static bool compile(shaderc_compiler_t compiler, const std::string &text, Stage stage, std::vector<uint32_t> &out, std::string &error) {
    shaderc_compile_options_t o = shaderc_compile_options_initialize();
    shaderc_compile_options_set_target_env(o, shaderc_target_env_opengl, shaderc_env_version_opengl_4_5);
    shaderc_compile_options_set_auto_bind_uniforms(o, true);
    shaderc_compile_options_set_auto_map_locations(o, true);
    shaderc_compile_options_set_suppress_warnings(o);
    shaderc_compilation_result_t r = shaderc_compile_into_spv(
        compiler, text.data(), text.size(), stage == VERTEX ? shaderc_vertex_shader : stage == FRAGMENT ? shaderc_fragment_shader : shaderc_compute_shader,
        STAGES[stage], "main", o);
    bool ok = shaderc_result_get_compilation_status(r) == shaderc_compilation_status_success;
    if (ok) {
        size_t n = shaderc_result_get_length(r) / 4;
        out.resize(n);
        memcpy(out.data(), shaderc_result_get_bytes(r), n * 4);
    } else {
        error = std::string(STAGES[stage]) + " shader: " + shaderc_result_get_error_message(r);
        // The line it is about, and the ones around it
        size_t a = error.find(std::string(STAGES[stage]) + ":", error.find("shader:") + 7);
        int line = a == std::string::npos ? 0 : atoi(error.c_str() + error.find(':', a) + 1);
        size_t from = 0;
        for (int i = 1; i < line + 2 && from < text.size(); i++) {
            size_t to = std::min(text.find('\n', from), text.size());
            if (i > line - 4) error += "\n> " + text.substr(from, std::min<size_t>(to - from, 300));
            from = to + 1;
        }
    }
    shaderc_result_release(r);
    shaderc_compile_options_release(o);
    return ok;
}

// ---------------------------------------------------------------- reading and changing SPIR-V

enum {
    OpName = 5, OpEntryPoint = 15, OpExecutionMode = 16, OpTypeInt = 21, OpTypeFloat = 22, OpTypeVector = 23, OpTypeMatrix = 24, OpTypeImage = 25,
    OpTypeSampledImage = 27, OpTypeArray = 28, OpTypeRuntimeArray = 29, OpTypeStruct = 30, OpTypePointer = 32, OpConstant = 43, OpFunction = 54,
    OpVariable = 59, OpDecorate = 71, OpMemberDecorate = 72
};
enum { BlockD = 2, BufferBlockD = 3, ArrayStrideD = 6, MatrixStrideD = 7, BuiltInD = 11, InvariantD = 18, LocationD = 30, BindingD = 33, SetD = 34, OffsetD = 35 };
enum { UniformConstant = 0, InputClass = 1, UniformClass = 2, OutputClass = 3, StorageClass = 12 };

struct Variable {
    uint32_t id, type;  // type: what the pointer points to
    int storage;
    std::string name;
};

struct Module {
    std::vector<uint32_t> &w;
    std::map<uint32_t, size_t> types;  // id -> where its instruction starts
    std::map<uint32_t, uint32_t> constants;
    std::map<uint32_t, std::string> names;
    std::map<uint32_t, std::map<uint32_t, uint32_t>> decorations;
    std::map<std::pair<uint32_t, uint32_t>, std::map<uint32_t, uint32_t>> members;
    std::vector<Variable> variables;
    std::set<uint32_t> used;  // numbers that show up in the code
    std::map<uint32_t, std::map<uint32_t, uint32_t>> wanted;  // decorations to be set
    size_t firstDecoration = 0;
    std::set<uint32_t> gone;  // variables to be left out

    explicit Module(std::vector<uint32_t> &words) : w(words) { read(); }

    static std::string text(const uint32_t *p, size_t words) {
        const char *c = (const char *)p;
        return std::string(c, strnlen(c, words * 4));
    }

    void read() {
        bool code = false;
        for (size_t i = 5; i < w.size();) {
            uint32_t op = w[i] & 0xffff, n = w[i] >> 16;
            if (!n || i + n > w.size()) return;
            if (op == OpFunction) code = true;
            if (code) {
                for (uint32_t k = 1; k < n; k++) used.insert(w[i + k]);
                i += n;
                continue;
            }
            switch (op) {
                case OpName: names[w[i + 1]] = text(&w[i + 2], n - 2); break;
                case OpExecutionMode:
                    if (n > 2 && w[i + 2] == 8) w[i + 2] = 7;  // the numbers of the rows stay the same: ours start at the bottom of the picture
                    break;
                case OpDecorate:
                case OpMemberDecorate:
                    if (!firstDecoration) firstDecoration = i;
                    if (op == OpDecorate) decorations[w[i + 1]][w[i + 2]] = n > 3 ? w[i + 3] : 0;
                    else members[{w[i + 1], w[i + 2]}][w[i + 3]] = n > 4 ? w[i + 4] : 0;
                    if (op == OpDecorate && w[i + 2] == BuiltInD) {
                        if (w[i + 3] == 5) w[i + 3] = 42;  // VertexId -> VertexIndex
                        if (w[i + 3] == 6) w[i + 3] = 43;  // InstanceId -> InstanceIndex
                    }
                    break;
                case OpConstant: constants[w[i + 2]] = w[i + 3]; break;
                case OpVariable: {
                    size_t p = types[w[i + 1]];
                    variables.push_back({w[i + 2], w[p + 3], (int)w[i + 3], names[w[i + 2]]});
                    break;
                }
                default:
                    if (op >= 19 && op <= 39) types[w[i + 1]] = i;
            }
            i += n;
        }
    }

    uint32_t opOf(uint32_t type) { return w[types[type]] & 0xffff; }
    uint32_t arg(uint32_t type, int i) { return w[types[type] + 1 + i]; }  // 1: the first after the number of the type

    bool builtIn(const Variable &v) {
        if (decorations[v.id].count(BuiltInD)) return true;
        uint32_t t = v.type;
        while (opOf(t) == OpTypeArray) t = arg(t, 1);
        return opOf(t) == OpTypeStruct && members.count({t, 0}) && members[{t, 0}].count(BuiltInD);
    }

    // How many places something takes between two shaders
    int locations(uint32_t t) {
        switch (opOf(t)) {
            case OpTypeMatrix: return (int)arg(t, 2);
            case OpTypeArray: return (int)constants[arg(t, 2)] * locations(arg(t, 1));
            case OpTypeStruct: {
                int n = 0;
                for (uint32_t i = 1; i < (w[types[t]] >> 16) - 1; i++) n += locations(arg(t, i));
                return n;
            }
            default: return 1;
        }
    }

    int base(uint32_t t) {  // 0 float, 1 int, 2 uint
        while (opOf(t) == OpTypeVector || opOf(t) == OpTypeMatrix || opOf(t) == OpTypeArray) t = arg(t, 1);
        return opOf(t) != OpTypeInt ? 0 : arg(t, 2) ? 1 : 2;
    }

    int size(uint32_t t, int matrixStride = 16) {
        switch (opOf(t)) {
            case OpTypeVector: return 4 * (int)arg(t, 2);
            case OpTypeMatrix: return matrixStride * (int)arg(t, 2);
            case OpTypeArray: return (int)constants[arg(t, 2)] * (int)decorations[t][ArrayStrideD];
            case OpTypeRuntimeArray: return 0;
            case OpTypeStruct: {
                int most = 0;
                for (uint32_t i = 0; i < (w[types[t]] >> 16) - 2; i++) {
                    auto &m = members[{t, i}];
                    int stride = m.count(MatrixStrideD) ? (int)m[MatrixStrideD] : 16;
                    most = std::max(most, (int)m[OffsetD] + size(arg(t, i + 1), stride));
                }
                return (most + 15) / 16 * 16;
            }
            default: return 4;
        }
    }

    // Writes what is wanted into the module. The same calculation in two shaders has to give the same position as well
    // (enchantment glint, outlines), so it is marked as not to be changed.
    void finish(bool invariant) {
        std::vector<uint32_t> out(w.begin(), w.begin() + 5);
        out.reserve(w.size() + 256);
        bool put = false;
        auto insert = [&] {
            put = true;
            for (auto &x : wanted) {
                for (auto &d : x.second) out.insert(out.end(), {4u << 16 | OpDecorate, x.first, d.first, d.second});
            }
        };
        for (size_t i = 5; i < w.size();) {
            uint32_t op = w[i] & 0xffff, n = w[i] >> 16;
            if (!n) break;
            if (!put && (i == firstDecoration || (op >= 19 && op <= 39))) insert();
            bool old = false;
            if (op == OpEntryPoint && !gone.empty()) {
                // The list of what the shader takes and gives comes after the name
                size_t k = i + 3;
                while (k < i + n && (w[k] >> 24)) k++;
                size_t start = out.size();
                out.insert(out.end(), w.begin() + i, w.begin() + k + 1);
                for (k++; k < i + n; k++) {
                    if (!gone.count(w[k])) out.push_back(w[k]);
                }
                out[start] = (uint32_t)(out.size() - start) << 16 | op;
                i += n;
                continue;
            }
            old = ((op == OpName || op == OpDecorate) && gone.count(w[i + 1])) || (op == OpVariable && gone.count(w[i + 2]));
            if (op == OpDecorate) {
                auto x = wanted.find(w[i + 1]);
                old = old || (x != wanted.end() && x->second.count(w[i + 2]));
                // OpenGL numbers uniforms as well
                old = old || (w[i + 2] == LocationD && x != wanted.end() && x->second.count(BindingD));
            }
            if (!old) out.insert(out.end(), w.begin() + i, w.begin() + i + n);
            if (invariant && op == OpMemberDecorate && w[i + 3] == BuiltInD && w[i + 4] == 0)
                out.insert(out.end(), {4u << 16 | OpMemberDecorate, w[i + 1], w[i + 2], InvariantD});
            if (invariant && op == OpDecorate && w[i + 2] == BuiltInD && w[i + 3] == 0) out.insert(out.end(), {3u << 16 | OpDecorate, w[i + 1], InvariantD});
            i += n;
        }
        w.swap(out);
    }
};

// Uniform blocks, textures and so on: one list for both shaders
static void connect(Module &m, int stage, Program &out) {
    for (auto &v : m.variables) {
        Slot s;
        uint32_t t = v.type;
        while (m.opOf(t) == OpTypeArray) t = m.arg(t, 1);
        if (v.storage == UniformClass || v.storage == StorageClass) {
            if (m.opOf(t) != OpTypeStruct) continue;
            s.kind = v.storage == StorageClass || m.decorations[t].count(BufferBlockD) ? Slot::STORAGE : Slot::UNIFORM;
            s.name = m.names[t];
            s.size = m.size(t);
        } else if (v.storage == UniformConstant) {
            bool sampled = m.opOf(t) == OpTypeSampledImage;
            if (sampled) t = m.arg(t, 1);
            if (m.opOf(t) != OpTypeImage) continue;
            uint32_t dim = m.arg(t, 2);
            s.compare = sampled && m.arg(t, 3) == 1;
            s.kind = dim == 5 ? Slot::TEXEL : sampled ? Slot::TEXTURE : Slot::IMAGE;
            s.shape = dim == 3 ? Slot::CUBE : dim == 2 ? Slot::VOLUME : dim == 0 ? Slot::LINE : Slot::FLAT;
            s.name = v.name;
        } else {
            continue;
        }
        if (!m.used.count(v.id)) s.stages = 0;
        else s.stages = stage;
        int at = -1;
        for (size_t i = 0; i < out.slots.size(); i++) {
            Slot &o = out.slots[i];
            if (o.name == s.name && o.kind == s.kind && o.shape == s.shape && o.compare == s.compare) at = (int)i;
        }
        if (at < 0) {
            at = (int)out.slots.size();
            out.slots.push_back(s);
        } else {
            out.slots[at].stages |= s.stages;
            out.slots[at].size = std::max(out.slots[at].size, s.size);
        }
        // The vertices as plain memory change with every piece of the world: a set of their own (see Mem::vertices)
        bool vertices = s.name == "CmVertices";
        m.wanted[v.id][SetD] = vertices;
        m.wanted[v.id][BindingD] = vertices ? 0 : at;
    }
}

bool translate(const std::string &vs, const std::string &fs, const std::vector<Attribute> &attrs, bool points, Program &out, std::string &error) {
    static thread_local shaderc_compiler_t compiler = shaderc_compiler_initialize();
    if (!compile(compiler, wrap(atLeast330(vs), points), VERTEX, out.code[0], error) || !compile(compiler, atLeast330(fs), FRAGMENT, out.code[1], error)) return false;
    Module v(out.code[0]), f(out.code[1]);

    // Attributes: by name, in the order of the vertex format; what it does not have comes after
    int extra = (int)attrs.size();
    for (auto &x : v.variables) {
        if (x.storage != InputClass || v.builtIn(x)) continue;
        Input in = {0, -1, v.base(x.type)};
        for (size_t i = 0; i < attrs.size(); i++) {
            if (attrs[i].name == x.name) in.attribute = (int)i;
        }
        in.location = in.attribute >= 0 ? in.attribute : extra;
        if (in.attribute < 0) extra += v.locations(x.type);
        v.wanted[x.id][LocationD] = in.location;
        out.inputs.push_back(in);
    }

    // What the vertex shader hands to the fragment shader: OpenGL connects it by name, Vulkan by number
    std::map<std::string, int> places;
    int next = 0;
    for (auto &x : v.variables) {
        if (x.storage != OutputClass || v.builtIn(x)) continue;
        places[x.name] = next;
        v.wanted[x.id][LocationD] = next;
        next += v.locations(x.type);
    }
    for (auto &x : f.variables) {
        if (x.storage != InputClass || f.builtIn(x)) continue;
        auto it = places.find(x.name);
        if (it != places.end()) {
            f.wanted[x.id][LocationD] = it->second;
        } else if (f.used.count(x.id)) {
            error = "the vertex shader does not write " + x.name;
            return false;
        } else {
            f.gone.insert(x.id);
        }
    }
    connect(v, 1, out);
    connect(f, 2, out);
    v.finish(true);
    f.finish(false);
    return true;
}

bool translateCompute(const std::string &src, Program &out, std::string &error) {
    static thread_local shaderc_compiler_t compiler = shaderc_compiler_initialize();
    if (!compile(compiler, atLeast330(src), COMPUTE, out.code[0], error)) return false;
    Module m(out.code[0]);
    connect(m, 4, out);
    m.finish(false);
    return true;
}

}  // namespace cv
