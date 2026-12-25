// Copyright (C) 2026 Nichtpino1. GPL-3.0-or-later, see LICENSE in the repository.
#include "glsl.h"

#include <TargetConditionals.h>
#include <cstdlib>
#include <cstring>
#include <regex>
#include <shaderc/shaderc.h>
#include <spirv_cross/spirv_cross_c.h>

namespace glsl {

static const int TEXTURES = 64;  // where the bindings of the textures start, apart from the buffers

static void replaceAll(std::string &s, const std::string &a, const std::string &b) {
    for (size_t i = 0; (i = s.find(a, i)) != std::string::npos; i += b.size()) s.replace(i, a.size(), b);
}

static const char *vectorOf(Base b, int n) {
    static const char *names[4][4] = {{"float", "vec2", "vec3", "vec4"}, {"int", "ivec2", "ivec3", "ivec4"},
                                      {"uint", "uvec2", "uvec3", "uvec4"}, {"bool", "bvec2", "bvec3", "bvec4"}};
    return names[b][n - 1];
}

// Everything that OpenGL allows and the compiler does not
static std::string prepare(std::string s, bool vertex, const Options &opt, std::vector<std::pair<std::string, std::vector<float>>> *starts) {
    size_t v = s.find("#version");
    if (v == std::string::npos) {
        s = "#version 330 core\n" + s;
    } else {
        if (v) s.erase(0, v);
        size_t n = s.find_first_of("0123456789"), e = s.find('\n');
        int number = n == std::string::npos ? 330 : atoi(s.c_str() + n);
        s.replace(0, e == std::string::npos ? s.size() : e, "#version " + std::to_string(std::max(number, 330)) + " core");
    }
    // Words that only this compiler keeps for itself. Iris for 1.17 brings its own texture2D(sampler2D sampler, vec2)
    static const std::regex sampler("\\bsampler\\b");
    s = std::regex_replace(s, sampler, "cm_sampler");
    for (const char *old : {"texture2D", "texture3D"}) {
        if (s.find(old) == std::string::npos) continue;
        std::regex own(std::string("\\bvec4\\s+") + old + "\\s*\\(");
        std::regex word(std::string("\\b") + old + "\\b");
        s = std::regex_replace(s, word, std::regex_search(s, own) ? std::string("cm_") + old : std::string("texture"));
    }
    // uniform vec2 a = vec2(1.0, 2.0); the number is kept aside
    if (s.find("uniform") != std::string::npos) {
        static const std::regex start("(uniform\\s+(?:(?:lowp|mediump|highp)\\s+)?\\w+\\s+(\\w+))\\s*=\\s*([^;]+);");
        std::smatch m;
        std::string rest = s, done;
        while (std::regex_search(rest, m, start)) {
            if (starts) {
                std::vector<float> values;
                std::string text = m[3];
                size_t open = text.find('(');
                const char *p = text.c_str() + (open == std::string::npos ? 0 : open + 1);
                while (*p) {
                    char *end;
                    float f = strtof(p, &end);
                    if (end == p) p++;
                    else values.push_back(f), p = end;
                }
                if (text.find("true") == 0) values = {1};
                starts->push_back({m[2], values});
            }
            done += m.prefix().str() + m[1].str() + ";";
            rest = m.suffix();
        }
        s = done + rest;
    }
    if (vertex) {
        for (auto &c : opt.casts) {
            std::regex in("\\bin\\s+(?:(?:lowp|mediump|highp)\\s+)?(float|int|uint|[iu]?vec[234])\\s+" + c.first + "\\s*;");
            std::smatch m;
            if (!std::regex_search(s, m, in)) continue;
            std::string type = m[1];
            int n = isdigit((unsigned char)type.back()) ? type.back() - '0' : 1;
            s = m.prefix().str() + "in " + vectorOf(c.second, n) + " cm_in_" + c.first + ";\n#define " + c.first + " " + type + "(cm_in_" + c.first + ")\n" + m.suffix().str();
        }
    }
    return s;
}

static bool toSpirv(const std::string &text, bool vertex, std::vector<uint32_t> &out, std::string &error) {
    static thread_local shaderc_compiler_t compiler = shaderc_compiler_initialize();
    shaderc_compile_options_t o = shaderc_compile_options_initialize();
    shaderc_compile_options_set_target_env(o, shaderc_target_env_vulkan, shaderc_env_version_vulkan_1_1);
    shaderc_compile_options_set_vulkan_rules_relaxed(o, true);  // loose uniforms end up in one block
    shaderc_compile_options_set_auto_bind_uniforms(o, true);
    shaderc_compile_options_set_auto_map_locations(o, true);
    shaderc_compile_options_set_suppress_warnings(o);
    shaderc_compilation_result_t r = shaderc_compile_into_spv(compiler, text.data(), text.size(), vertex ? shaderc_vertex_shader : shaderc_fragment_shader,
                                                              vertex ? "vertex" : "fragment", "main", o);
    bool ok = shaderc_result_get_compilation_status(r) == shaderc_compilation_status_success;
    if (ok) {
        const uint32_t *w = (const uint32_t *)shaderc_result_get_bytes(r);
        out.assign(w, w + shaderc_result_get_length(r) / 4);
    } else {
        error = shaderc_result_get_error_message(r);
        size_t a = error.find(':');
        int line = a == std::string::npos ? 0 : atoi(error.c_str() + a + 1);
        size_t from = 0;
        for (int i = 1; i < line + 2 && from < text.size(); i++) {
            size_t to = std::min(text.find('\n', from), text.size());
            if (i > line - 3) error += "\n> " + text.substr(from, std::min<size_t>(to - from, 300));
            from = to + 1;
        }
    }
    shaderc_result_release(r);
    shaderc_compile_options_release(o);
    return ok;
}

struct Session {
    spvc_context ctx = nullptr;
    spvc_compiler c = nullptr;
    spvc_resources res = nullptr;
    ~Session() {
        if (ctx) spvc_context_destroy(ctx);
    }
    std::vector<spvc_reflected_resource> list(spvc_resource_type t) {
        const spvc_reflected_resource *l = nullptr;
        size_t n = 0;
        spvc_resources_get_resource_list_for_type(res, t, &l, &n);
        return std::vector<spvc_reflected_resource>(l, l + n);
    }
};

static bool open(Session &s, const std::vector<uint32_t> &spirv, bool vertex, const std::string &src, std::string &error) {
    spvc_parsed_ir ir;
    if (spvc_context_create(&s.ctx) != SPVC_SUCCESS) return false;
    if (spvc_context_parse_spirv(s.ctx, spirv.data(), spirv.size(), &ir) != SPVC_SUCCESS
        || spvc_context_create_compiler(s.ctx, SPVC_BACKEND_MSL, ir, SPVC_CAPTURE_MODE_TAKE_OWNERSHIP, &s.c) != SPVC_SUCCESS) {
        error = spvc_context_get_last_error_string(s.ctx);
        return false;
    }
    spvc_compiler_options o;
    spvc_compiler_create_compiler_options(s.c, &o);
    spvc_compiler_options_set_uint(o, SPVC_COMPILER_OPTION_MSL_VERSION, SPVC_MAKE_MSL_VERSION(2, 3, 0));
    spvc_compiler_options_set_bool(o, SPVC_COMPILER_OPTION_MSL_PAD_FRAGMENT_OUTPUT_COMPONENTS, SPVC_TRUE);
#if TARGET_OS_OSX
    spvc_compiler_options_set_uint(o, SPVC_COMPILER_OPTION_MSL_PLATFORM, SPVC_MSL_PLATFORM_MACOS);
#else
    spvc_compiler_options_set_uint(o, SPVC_COMPILER_OPTION_MSL_PLATFORM, SPVC_MSL_PLATFORM_IOS);
    spvc_compiler_options_set_bool(o, SPVC_COMPILER_OPTION_MSL_IOS_SUPPORT_BASE_VERTEX_INSTANCE, SPVC_TRUE);
#endif
    spvc_compiler_options_set_bool(o, SPVC_COMPILER_OPTION_MSL_TEXTURE_BUFFER_NATIVE, SPVC_TRUE);
    spvc_compiler_options_set_bool(o, SPVC_COMPILER_OPTION_MSL_ENABLE_POINT_SIZE_BUILTIN, src.find("gl_PointSize") != std::string::npos ? SPVC_TRUE : SPVC_FALSE);
    if (vertex) {
        // OpenGL's depth range is -1..1 and its pictures start at the bottom
        spvc_compiler_options_set_bool(o, SPVC_COMPILER_OPTION_FIXUP_DEPTH_CONVENTION, SPVC_TRUE);
        spvc_compiler_options_set_bool(o, SPVC_COMPILER_OPTION_FLIP_VERTEX_Y, SPVC_TRUE);
        spvc_compiler_create_shader_resources(s.c, &s.res);
    } else {
        spvc_set active;
        spvc_compiler_get_active_interface_variables(s.c, &active);
        spvc_compiler_create_shader_resources_for_active_variables(s.c, &s.res, active);
        spvc_compiler_set_enabled_interface_variables(s.c, active);
    }
    spvc_compiler_install_compiler_options(s.c, o);
    return true;
}

static Base baseOf(spvc_type t) {
    switch (spvc_type_get_basetype(t)) {
        case SPVC_BASETYPE_INT8: case SPVC_BASETYPE_INT16: case SPVC_BASETYPE_INT32: return INT;
        case SPVC_BASETYPE_UINT8: case SPVC_BASETYPE_UINT16: case SPVC_BASETYPE_UINT32: return UINT;
        case SPVC_BASETYPE_BOOLEAN: return BOOL;
        default: return FLOAT;
    }
}

static int lengthOf(spvc_type t) {
    int n = 1;
    for (unsigned i = 0; i < spvc_type_get_num_array_dimensions(t); i++) n *= (int)std::max(1u, spvc_type_get_array_dimension(t, i));
    return n;
}

static int locationsOf(Session &s, const spvc_reflected_resource &r) {
    spvc_type t = spvc_compiler_get_type_handle(s.c, r.type_id);
    return std::max(1, (int)spvc_type_get_columns(t)) * lengthOf(t);
}

static void slot(Session &s, bool vertex, unsigned id, unsigned binding, int buffer, int texture) {
    spvc_compiler_set_decoration(s.c, id, SpvDecorationDescriptorSet, 0);
    spvc_compiler_set_decoration(s.c, id, SpvDecorationBinding, binding);
    spvc_msl_resource_binding b;
    spvc_msl_resource_binding_init(&b);
    b.stage = vertex ? SpvExecutionModelVertex : SpvExecutionModelFragment;
    b.desc_set = 0;
    b.binding = binding;
    if (buffer >= 0) b.msl_buffer = buffer;
    if (texture >= 0) b.msl_texture = b.msl_sampler = texture;
    spvc_compiler_msl_add_resource_binding(s.c, &b);
}

// The members of the block with the loose uniforms, also the ones inside of structs
static void members(Session &s, int stage, spvc_type_id id, int base, const std::string &before, Program &out) {
    spvc_type t = spvc_compiler_get_type_handle(s.c, id);
    spvc_type_id plain = spvc_type_get_base_type_id(t);
    for (unsigned i = 0; i < spvc_type_get_num_member_types(t); i++) {
        spvc_type_id mid = spvc_type_get_member_type(t, i);
        spvc_type m = spvc_compiler_get_type_handle(s.c, mid);
        unsigned off = 0, stride = 0, column = 0;
        spvc_compiler_type_struct_member_offset(s.c, t, i, &off);
        bool array = spvc_type_get_num_array_dimensions(m) > 0;
        if (array) spvc_compiler_type_struct_member_array_stride(s.c, t, i, &stride);
        const char *raw = spvc_compiler_get_member_name(s.c, plain, i);
        std::string name = before + (raw ? raw : "");
        int count = lengthOf(m);
        if (spvc_type_get_basetype(m) == SPVC_BASETYPE_STRUCT) {
            for (int k = 0; k < count; k++) {
                members(s, stage, spvc_type_get_base_type_id(m), base + off + k * stride, array ? name + "[" + std::to_string(k) + "]." : name + ".", out);
            }
            continue;
        }
        int cols = (int)spvc_type_get_columns(m);
        if (cols > 1) spvc_compiler_type_struct_member_matrix_stride(s.c, t, i, &column);
        Uniform *u = nullptr;
        for (auto &k : out.uniforms) if (k.name == name) u = &k;
        if (!u) {
            out.uniforms.push_back({});
            u = &out.uniforms.back();
            u->name = name;
        }
        u->base = baseOf(m);
        u->rows = (int)spvc_type_get_vector_size(m);
        u->cols = cols;
        u->count = count;
        u->array = array;
        u->off[stage] = base + (int)off;
        u->stride[stage] = (int)stride;
        u->column[stage] = (int)column;
    }
}

static bool finish(Session &s, bool vertex, Program &out, std::string &error) {
    int stage = vertex ? 0 : 1, buffers = 0, textures = 0;
    for (auto &r : s.list(SPVC_RESOURCE_TYPE_UNIFORM_BUFFER)) {
        size_t size = 0;
        spvc_compiler_get_declared_struct_size(s.c, spvc_compiler_get_type_handle(s.c, r.base_type_id), &size);
        int at = buffers++;
        slot(s, vertex, r.id, at, at, -1);
        if (strstr(r.name, "gl_DefaultUniformBlock")) {
            out.globals[stage] = ((int)size + 15) & ~15;
            out.globalsSlot[stage] = at;
            members(s, stage, r.base_type_id, 0, "", out);
            continue;
        }
        Block *b = nullptr;
        for (auto &k : out.blocks) if (k.name == r.name) b = &k;
        if (!b) {
            out.blocks.push_back({});
            b = &out.blocks.back();
            b->name = r.name;
        }
        b->size = std::max(b->size, ((int)size + 15) & ~15);
        b->slot[stage] = at;
    }
    for (auto &r : s.list(SPVC_RESOURCE_TYPE_SAMPLED_IMAGE)) {
        spvc_type t = spvc_compiler_get_type_handle(s.c, r.type_id);
        Sampler *b = nullptr;
        for (auto &k : out.samplers) if (k.name == r.name) b = &k;
        if (!b) {
            out.samplers.push_back({});
            b = &out.samplers.back();
            b->name = r.name;
        }
        SpvDim dim = spvc_type_get_image_dimension(t);
        b->kind = dim == SpvDimCube ? Sampler::CUBE : dim == SpvDim3D ? Sampler::VOLUME : dim == SpvDimBuffer ? Sampler::BUFFER
                  : spvc_type_get_image_arrayed(t) ? Sampler::ARRAY : Sampler::FLAT;
        b->base = baseOf(spvc_compiler_get_type_handle(s.c, spvc_type_get_image_sampled_type(t)));
        b->shadow = spvc_type_get_image_is_depth(t);
        b->count = lengthOf(t);
        b->slot[stage] = textures;
        slot(s, vertex, r.id, TEXTURES + textures, -1, textures);
        textures += b->count;
    }
    const char *src = nullptr;
    if (spvc_compiler_compile(s.c, &src) != SPVC_SUCCESS) {
        error = std::string(vertex ? "vertex shader: " : "fragment shader: ") + spvc_context_get_last_error_string(s.ctx);
        return false;
    }
    out.msl[stage] = src;
    return true;
}

bool check(const std::string &src, bool vertex, std::string &error) {
    std::vector<uint32_t> v;
    return toSpirv(prepare(src, vertex, {}, nullptr), vertex, v, error);
}

bool build(const std::string &vs, const std::string &fs, const Options &opt, Program &out, std::string &error) {
    std::vector<std::pair<std::string, std::vector<float>>> starts;
    std::string text[2] = {prepare(vs, true, opt, &starts), prepare(fs, false, opt, &starts)};
    std::vector<uint32_t> spirv[2];
    Session a, b;
    if (!toSpirv(text[0], true, spirv[0], error) || !toSpirv(text[1], false, spirv[1], error) || !open(a, spirv[0], true, text[0], error)
        || !open(b, spirv[1], false, text[1], error)) return false;

    // Attributes: where the program asked for them, the others on what is free
    int used = 0;
    std::vector<spvc_reflected_resource> inputs = a.list(SPVC_RESOURCE_TYPE_STAGE_INPUT);
    auto plain = [](const spvc_reflected_resource &r) { return std::string(r.name).rfind("cm_in_", 0) == 0 ? std::string(r.name + 6) : std::string(r.name); };
    for (auto &r : inputs) {
        auto it = opt.inputs.find(plain(r));
        if (it != opt.inputs.end()) used |= ((1 << locationsOf(a, r)) - 1) << it->second;
    }
    for (auto &r : inputs) {
        spvc_type t = spvc_compiler_get_type_handle(a.c, r.type_id);
        Input in;
        in.name = plain(r);
        in.base = baseOf(t);
        in.size = (int)spvc_type_get_vector_size(t);
        in.columns = locationsOf(a, r);
        auto it = opt.inputs.find(in.name);
        if (it != opt.inputs.end()) {
            in.location = it->second;
        } else {
            int mask = (1 << in.columns) - 1, at = 0;
            std::regex fixed("layout\\s*\\(\\s*location\\s*=\\s*(\\d+)\\s*\\)\\s*in\\s+\\w+\\s+" + in.name + "\\b");
            std::smatch m;
            if (std::regex_search(text[0], m, fixed)) at = atoi(m[1].str().c_str());
            else while (used & mask << at) at++;
            in.location = at;
            used |= mask << at;
        }
        spvc_compiler_set_decoration(a.c, r.id, SpvDecorationLocation, in.location);
        out.inputs.push_back(in);
    }

    // OpenGL connects the two shaders by name, Metal by number
    std::map<std::string, int> places;
    int next = 0;
    for (auto &r : a.list(SPVC_RESOURCE_TYPE_STAGE_OUTPUT)) {
        places[r.name] = next;
        spvc_compiler_set_decoration(a.c, r.id, SpvDecorationLocation, next);
        next += locationsOf(a, r);
    }
    for (auto &r : b.list(SPVC_RESOURCE_TYPE_STAGE_INPUT)) {
        auto it = places.find(r.name);
        if (it == places.end()) {
            error = std::string("the vertex shader does not write ") + r.name;
            return false;
        }
        spvc_compiler_set_decoration(b.c, r.id, SpvDecorationLocation, it->second);
    }
    for (auto &r : b.list(SPVC_RESOURCE_TYPE_STAGE_OUTPUT)) {
        auto it = opt.outputs.find(r.name);
        if (it != opt.outputs.end()) spvc_compiler_set_decoration(b.c, r.id, SpvDecorationLocation, it->second);
        out.outputs |= ((1 << locationsOf(b, r)) - 1) << spvc_compiler_get_decoration(b.c, r.id, SpvDecorationLocation);
    }

    if (!finish(a, true, out, error) || !finish(b, false, out, error)) return false;
    // The same calculation in two shaders must give the same depth
    size_t p = out.msl[0].find("[[position]]");
    if (p != std::string::npos) out.msl[0].replace(p, 12, "[[position, invariant]]");
    out.vertexId = out.msl[0].find("[[vertex_id]]") != std::string::npos;
    out.fragDepth = out.msl[1].find("[[depth(") != std::string::npos;
    for (auto &s : starts) for (auto &u : out.uniforms) if (u.name == s.first) u.start = s.second;
    return true;
}

std::string orReverse(std::string msl) {
    size_t c = msl.find(" [[color(0)]]");
    size_t f = msl.find(" main0(", c == std::string::npos ? 0 : c);
    if (c == std::string::npos || f == std::string::npos) return msl;
    size_t n = msl.rfind(' ', c - 1) + 1;
    std::string name = "out." + msl.substr(n, c - n);
    replaceAll(msl, "return out;", name + " = float4((uint4(round(saturate(" + name + ") * 255.0)) | (255u - uint4(round(cm_dst * 255.0)))) & 255u) / 255.0;\n    return out;");
    size_t p = f + 7;
    msl.insert(p, msl[p] == ')' ? "float4 cm_dst [[color(0)]]" : "float4 cm_dst [[color(0)]], ");
    return msl;
}

}  // namespace glsl
