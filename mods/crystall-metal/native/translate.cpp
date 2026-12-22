// Copyright (C) 2026 Nichtpino1. GPL-3.0-or-later, see LICENSE in the repository.
#include "translate.h"

#include <TargetConditionals.h>
#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <map>
#include <shaderc/shaderc.h>
#include <spirv_cross/spirv_cross_c.h>

namespace cm {

static const int TEXTURE_BINDING = 64;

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

static bool toSpirv(shaderc_compiler_t compiler, const std::string &src, bool vertex, std::vector<uint32_t> &out, std::string &error) {
    shaderc_compile_options_t o = shaderc_compile_options_initialize();
    shaderc_compile_options_set_target_env(o, shaderc_target_env_opengl, shaderc_env_version_opengl_4_5);
    shaderc_compile_options_set_auto_bind_uniforms(o, true);
    shaderc_compile_options_set_auto_map_locations(o, true);
    shaderc_compile_options_set_suppress_warnings(o);
    std::string text = atLeast330(src);
    // The tests keep what is being compiled, to see it after a crash of the compiler
    static const char *keep = getenv("CRYSTALL_METAL_KEEP");
    std::string kept;
    if (keep) {
        static std::atomic<int> count{0};
        kept = std::string(keep) + "/" + std::to_string(count++) + (vertex ? ".vert" : ".frag");
        if (FILE *file = fopen(kept.c_str(), "w")) {
            fwrite(text.data(), 1, text.size(), file);
            fclose(file);
        }
    }
    shaderc_compilation_result_t r = shaderc_compile_into_spv(
        compiler, text.data(), text.size(), vertex ? shaderc_vertex_shader : shaderc_fragment_shader, vertex ? "vertex" : "fragment", "main", o);
    if (keep) remove(kept.c_str());
    bool ok = shaderc_result_get_compilation_status(r) == shaderc_compilation_status_success;
    if (ok) {
        const uint32_t *w = (const uint32_t *)shaderc_result_get_bytes(r);
        out.assign(w, w + shaderc_result_get_length(r) / 4);
    } else {
        error = std::string(vertex ? "vertex shader: " : "fragment shader: ") + shaderc_result_get_error_message(r);
        // The line it is about, and the ones around it
        size_t a = error.find(vertex ? "vertex:" : "fragment:", error.find("shader:") + 7);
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

struct Session {
    spvc_context ctx = nullptr;
    spvc_compiler c = nullptr;
    spvc_resources res = nullptr;
    ~Session() {
        if (ctx) spvc_context_destroy(ctx);
    }
};

static std::vector<spvc_reflected_resource> list(Session &s, spvc_resource_type t) {
    const spvc_reflected_resource *l = nullptr;
    size_t n = 0;
    spvc_resources_get_resource_list_for_type(s.res, t, &l, &n);
    return std::vector<spvc_reflected_resource>(l, l + n);
}

static int locationsOf(Session &s, const spvc_reflected_resource &r) {
    spvc_type t = spvc_compiler_get_type_handle(s.c, r.type_id);
    int n = (int)spvc_type_get_columns(t);
    if (n < 1) n = 1;
    for (unsigned i = 0; i < spvc_type_get_num_array_dimensions(t); i++) n *= (int)spvc_type_get_array_dimension(t, i);
    return n;
}

static bool open(Session &s, const std::vector<uint32_t> &spirv, bool vertex, const Options &opt, std::string &error) {
    spvc_parsed_ir ir;
    if (spvc_context_create(&s.ctx) != SPVC_SUCCESS) return false;
    if (spvc_context_parse_spirv(s.ctx, spirv.data(), spirv.size(), &ir) != SPVC_SUCCESS
        || spvc_context_create_compiler(s.ctx, SPVC_BACKEND_MSL, ir, SPVC_CAPTURE_MODE_TAKE_OWNERSHIP, &s.c) != SPVC_SUCCESS) {
        error = spvc_context_get_last_error_string(s.ctx);
        return false;
    }
    spvc_compiler_options o;
    spvc_compiler_create_compiler_options(s.c, &o);
    spvc_compiler_options_set_uint(o, SPVC_COMPILER_OPTION_MSL_VERSION, SPVC_MAKE_MSL_VERSION(2, 4, 0));
    // Metal refuses a shader that writes fewer numbers than the picture has (the water mask of 26.4)
    spvc_compiler_options_set_bool(o, SPVC_COMPILER_OPTION_MSL_PAD_FRAGMENT_OUTPUT_COMPONENTS, SPVC_TRUE);
#if TARGET_OS_OSX
    spvc_compiler_options_set_uint(o, SPVC_COMPILER_OPTION_MSL_PLATFORM, SPVC_MSL_PLATFORM_MACOS);
#else
    spvc_compiler_options_set_uint(o, SPVC_COMPILER_OPTION_MSL_PLATFORM, SPVC_MSL_PLATFORM_IOS);
#endif
    spvc_compiler_options_set_bool(o, SPVC_COMPILER_OPTION_MSL_TEXTURE_BUFFER_NATIVE, SPVC_TRUE);
    spvc_compiler_options_set_bool(o, SPVC_COMPILER_OPTION_MSL_ENABLE_POINT_SIZE_BUILTIN, opt.points ? SPVC_TRUE : SPVC_FALSE);
    if (vertex) {
        // OpenGL's depth range is -1..1 and its pictures start at the bottom
        spvc_compiler_options_set_bool(o, SPVC_COMPILER_OPTION_FIXUP_DEPTH_CONVENTION, opt.zeroToOne ? SPVC_FALSE : SPVC_TRUE);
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

static std::string nameOf(Session &s, const spvc_reflected_resource &r, const Options &opt) {
    if (opt.spirv[0].empty()) return r.name;
    unsigned b = spvc_compiler_get_decoration(s.c, r.id, SpvDecorationBinding);
    return b < opt.bindings.size() ? opt.bindings[b] : r.name;
}

static bool finish(Session &s, bool vertex, const Options &opt, Program &prog, Shader &out, std::string &error) {
    SpvExecutionModel stage = vertex ? SpvExecutionModelVertex : SpvExecutionModelFragment;
    std::vector<spvc_reflected_resource> buffers = list(s, SPVC_RESOURCE_TYPE_UNIFORM_BUFFER);
    for (auto &r : list(s, SPVC_RESOURCE_TYPE_STORAGE_BUFFER)) buffers.push_back(r);
    for (auto &r : buffers) {
        unsigned slot = (unsigned)out.buffers.size();
        out.buffers.push_back(nameOf(s, r, opt));
        spvc_compiler_set_decoration(s.c, r.id, SpvDecorationDescriptorSet, 0);
        spvc_compiler_set_decoration(s.c, r.id, SpvDecorationBinding, slot);
        spvc_msl_resource_binding b;
        spvc_msl_resource_binding_init(&b);
        b.stage = stage;
        b.desc_set = 0;
        b.binding = slot;
        b.msl_buffer = slot;
        spvc_compiler_msl_add_resource_binding(s.c, &b);
    }
    std::vector<spvc_reflected_resource> images = list(s, SPVC_RESOURCE_TYPE_SAMPLED_IMAGE);
    // What an earlier step of the same pass has drawn: read like any other picture
    for (auto &r : list(s, SPVC_RESOURCE_TYPE_SUBPASS_INPUT)) images.push_back(r);
    for (auto &r : images) {
        unsigned slot = (unsigned)out.textures.size();
        spvc_type t = spvc_compiler_get_type_handle(s.c, r.type_id);
        SpvDim dim = spvc_type_get_image_dimension(t);
        out.textures.push_back({nameOf(s, r, opt), dim == SpvDimCube ? Texture::CUBE : dim == SpvDim3D ? Texture::VOLUME
                                        : spvc_type_get_image_is_depth(t) ? Texture::DEPTH : Texture::FLAT});
        spvc_compiler_set_decoration(s.c, r.id, SpvDecorationDescriptorSet, 0);
        spvc_compiler_set_decoration(s.c, r.id, SpvDecorationBinding, TEXTURE_BINDING + slot);
        spvc_msl_resource_binding b;
        spvc_msl_resource_binding_init(&b);
        b.stage = stage;
        b.desc_set = 0;
        b.binding = TEXTURE_BINDING + slot;
        b.msl_texture = slot;
        b.msl_sampler = slot;
        spvc_compiler_msl_add_resource_binding(s.c, &b);
    }
    if (!list(s, SPVC_RESOURCE_TYPE_PUSH_CONSTANT).empty()) {
        spvc_msl_resource_binding b;
        spvc_msl_resource_binding_init(&b);
        b.stage = stage;
        b.desc_set = SPVC_MSL_PUSH_CONSTANT_DESC_SET;
        b.binding = SPVC_MSL_PUSH_CONSTANT_BINDING;
        b.msl_buffer = opt.pushSlot;
        spvc_compiler_msl_add_resource_binding(s.c, &b);
        prog.push = true;
    }
    const char *src = nullptr;
    if (spvc_compiler_compile(s.c, &src) != SPVC_SUCCESS) {
        error = std::string(vertex ? "vertex shader: " : "fragment shader: ") + spvc_context_get_last_error_string(s.ctx);
        return false;
    }
    out.msl = src;
    return true;
}

static void replaceAll(std::string &s, const std::string &a, const std::string &b) {
    for (size_t i = 0; (i = s.find(a, i)) != std::string::npos; i += b.size()) s.replace(i, a.size(), b);
}

static void orReverse(std::string &msl) {
    size_t c = msl.find(" [[color(0)]]");
    size_t f = msl.find(" main0(", c == std::string::npos ? 0 : c);
    if (c == std::string::npos || f == std::string::npos) return;
    size_t n = msl.rfind(' ', c - 1) + 1;
    std::string name = "out." + msl.substr(n, c - n);
    replaceAll(msl, "return out;", name + " = float4((uint4(round(saturate(" + name + ") * 255.0)) | (255u - uint4(round(cm_dst * 255.0)))) & 255u) / 255.0;\n    return out;");
    size_t p = f + 7;
    msl.insert(p, msl[p] == ')' ? "float4 cm_dst [[color(0)]]" : "float4 cm_dst [[color(0)]], ");
}

bool translate(const std::string &vs, const std::string &fs, const std::vector<Attribute> &attrs, const Options &opt,
               Program &out, std::string &error) {
    static thread_local shaderc_compiler_t compiler = shaderc_compiler_initialize();
    bool ready = !opt.spirv[0].empty();
    std::vector<uint32_t> v = opt.spirv[0], f = opt.spirv[1];
    if (!ready && (!toSpirv(compiler, vs, true, v, error) || !toSpirv(compiler, fs, false, f, error))) return false;
    Session a, b;
    if (!open(a, v, true, opt, error) || !open(b, f, false, opt, error)) return false;

    // Attributes: by name, in the order of the vertex format; what it does not have comes after
    int extra = (int)attrs.size();
    for (auto &r : list(a, SPVC_RESOURCE_TYPE_STAGE_INPUT)) {
        Input in = {0, -1, false, false};
        for (size_t i = 0; i < attrs.size(); i++) {
            if (ready ? attrs[i].location == (int)spvc_compiler_get_decoration(a.c, r.id, SpvDecorationLocation) : attrs[i].name == r.name)
                in.attribute = (int)i;
        }
        spvc_basetype t = spvc_type_get_basetype(spvc_compiler_get_type_handle(a.c, r.type_id));
        in.isInt = t == SPVC_BASETYPE_INT32;
        in.isUint = t == SPVC_BASETYPE_UINT32;
        in.location = in.attribute >= 0 ? in.attribute : extra;
        if (in.attribute < 0) extra += locationsOf(a, r);
        spvc_compiler_set_decoration(a.c, r.id, SpvDecorationLocation, in.location);
        out.inputs.push_back(in);
    }

    // What the vertex shader hands to the fragment shader: OpenGL connects it by name, Metal by number
    std::map<std::string, int> places;
    int next = 0;
    for (auto &r : ready ? std::vector<spvc_reflected_resource>() : list(a, SPVC_RESOURCE_TYPE_STAGE_OUTPUT)) {
        places[r.name] = next;
        spvc_compiler_set_decoration(a.c, r.id, SpvDecorationLocation, next);
        next += locationsOf(a, r);
    }
    for (auto &r : ready ? std::vector<spvc_reflected_resource>() : list(b, SPVC_RESOURCE_TYPE_STAGE_INPUT)) {
        auto it = places.find(r.name);
        if (it == places.end()) {
            error = std::string("the vertex shader does not write ") + r.name;
            return false;
        }
        spvc_compiler_set_decoration(b.c, r.id, SpvDecorationLocation, it->second);
    }

    if (!finish(a, true, opt, out, out.vertex, error) || !finish(b, false, opt, out, out.fragment, error)) return false;
    // The same calculation in two shaders must give the same depth (enchantment glint, outlines)
    size_t p = out.vertex.msl.find("[[position]]");
    if (p != std::string::npos) out.vertex.msl.replace(p, 12, "[[position, invariant]]");
    if (opt.orReverse) orReverse(out.fragment.msl);
    return true;
}

}  // namespace cm
