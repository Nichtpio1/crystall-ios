// Copyright (C) 2026 Nichtpino1. GPL-3.0-or-later, see LICENSE in the repository.
#include "translate.h"

#include <TargetConditionals.h>
#include <cstdlib>
#include <map>
#include <shaderc/shaderc.h>
#include <spirv_cross/spirv_cross_c.h>

namespace cm {

static const int TEXTURE_BINDING = 64;
static const int SAMPLERS = 16;  // Metal has no more of them in one shader; textures can be 31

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

static bool toSpirv(shaderc_compiler_t compiler, const std::string &src, Stage stage, std::vector<uint32_t> &out, std::string &error) {
    shaderc_compile_options_t o = shaderc_compile_options_initialize();
    shaderc_compile_options_set_target_env(o, shaderc_target_env_opengl, shaderc_env_version_opengl_4_5);
    shaderc_compile_options_set_auto_bind_uniforms(o, true);
    shaderc_compile_options_set_auto_map_locations(o, true);
    shaderc_compile_options_set_suppress_warnings(o);
    std::string text = atLeast330(src);
    shaderc_compilation_result_t r = shaderc_compile_into_spv(
        compiler, text.data(), text.size(), stage == VERTEX ? shaderc_vertex_shader : stage == FRAGMENT ? shaderc_fragment_shader : shaderc_compute_shader,
        STAGES[stage], "main", o);
    bool ok = shaderc_result_get_compilation_status(r) == shaderc_compilation_status_success;
    if (ok) {
        const uint32_t *w = (const uint32_t *)shaderc_result_get_bytes(r);
        out.assign(w, w + shaderc_result_get_length(r) / 4);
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

static int locationsOf(Session &s, spvc_type_id id) {
    spvc_type t = spvc_compiler_get_type_handle(s.c, id);
    int n = std::max(1, (int)spvc_type_get_columns(t));
    // Every member of a struct has a place of its own
    if (unsigned members = spvc_type_get_num_member_types(t)) {
        n = 0;
        for (unsigned i = 0; i < members; i++) n += locationsOf(s, spvc_type_get_member_type(t, i));
    }
    for (unsigned i = 0; i < spvc_type_get_num_array_dimensions(t); i++) n *= (int)spvc_type_get_array_dimension(t, i);
    return n;
}

static bool open(Session &s, const std::vector<uint32_t> &spirv, Stage stage, const Options &opt, std::string &error) {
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
    // Every chip since the A9 has it: shader packs on 26.3 find the corners of a block's side with it
    spvc_compiler_options_set_bool(o, SPVC_COMPILER_OPTION_MSL_IOS_SUPPORT_BASE_VERTEX_INSTANCE, SPVC_TRUE);
#endif
    spvc_compiler_options_set_bool(o, SPVC_COMPILER_OPTION_MSL_TEXTURE_BUFFER_NATIVE, SPVC_TRUE);
    spvc_compiler_options_set_bool(o, SPVC_COMPILER_OPTION_MSL_ENABLE_POINT_SIZE_BUILTIN, opt.points ? SPVC_TRUE : SPVC_FALSE);
    if (stage == VERTEX) {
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

// Shaders of packs may read more pictures than Metal has samplers. How the pack's own buffers are read is always the
// same (ShaderRenderer.bind), so their samplers can be written into the shader. False: it has to be handed over.
static bool builtIn(Session &s, const spvc_reflected_resource &r, const std::string &name, int round, spvc_msl_constexpr_sampler &c) {
    spvc_type t = spvc_compiler_get_type_handle(s.c, r.type_id);
    if (spvc_type_get_image_dimension(t) != SpvDim2D || spvc_type_get_image_is_depth(t)) return false;
    spvc_msl_constexpr_sampler_init(&c);
    c.coord = SPVC_MSL_SAMPLER_COORD_NORMALIZED;
    c.min_filter = c.mag_filter = SPVC_MSL_SAMPLER_FILTER_NEAREST;
    c.mip_filter = SPVC_MSL_SAMPLER_MIP_FILTER_NONE;
    c.s_address = c.t_address = c.r_address = SPVC_MSL_SAMPLER_ADDRESS_CLAMP_TO_EDGE;
    spvc_basetype b = spvc_type_get_basetype(spvc_compiler_get_type_handle(s.c, spvc_type_get_image_sampled_type(t)));
    if (b == SPVC_BASETYPE_INT32 || b == SPVC_BASETYPE_UINT32) return true;
    if (name.compare(0, 8, "depthtex") == 0 || name.compare(0, 9, "shadowtex") == 0) return true;
    c.min_filter = c.mag_filter = SPVC_MSL_SAMPLER_FILTER_LINEAR;
    if (name.compare(0, 11, "shadowcolor") == 0) return true;
    // Only when that is not enough: a few packs put pictures of their own in place of these
    c.mip_filter = SPVC_MSL_SAMPLER_MIP_FILTER_LINEAR;
    return round && name.compare(0, 8, "colortex") == 0;
}

static bool finish(Session &s, Stage kind, const Options &opt, Program &prog, Shader &out, std::string &error) {
    SpvExecutionModel stage = kind == VERTEX ? SpvExecutionModelVertex : kind == FRAGMENT ? SpvExecutionModelFragment : SpvExecutionModelGLCompute;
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
    std::vector<bool> own(images.size());
    int samplers = (int)images.size();
    for (int round = 0; round < 2; round++) {
        for (size_t i = 0; i < images.size() && samplers > SAMPLERS; i++) {
            spvc_msl_constexpr_sampler c;
            if (own[i] || !builtIn(s, images[i], nameOf(s, images[i], opt), round, c)) continue;
            spvc_compiler_msl_remap_constexpr_sampler(s.c, images[i].id, &c);
            own[i] = true;
            samplers--;
        }
    }
    samplers = 0;
    size_t written = images.size();
    for (auto &r : list(s, SPVC_RESOURCE_TYPE_STORAGE_IMAGE)) images.push_back(r);
    for (size_t i = 0; i < images.size(); i++) {
        auto &r = images[i];
        unsigned slot = (unsigned)out.textures.size();
        spvc_type t = spvc_compiler_get_type_handle(s.c, r.type_id);
        SpvDim dim = spvc_type_get_image_dimension(t);
        int sampler = i >= written || own[i] ? -1 : samplers++;
        out.textures.push_back({nameOf(s, r, opt), i >= written ? Texture::IMAGE : dim == SpvDimCube ? Texture::CUBE : dim == SpvDim3D ? Texture::VOLUME
                                        : spvc_type_get_image_is_depth(t) ? Texture::DEPTH : Texture::FLAT, sampler});
        spvc_compiler_set_decoration(s.c, r.id, SpvDecorationDescriptorSet, 0);
        spvc_compiler_set_decoration(s.c, r.id, SpvDecorationBinding, TEXTURE_BINDING + slot);
        spvc_msl_resource_binding b;
        spvc_msl_resource_binding_init(&b);
        b.stage = stage;
        b.desc_set = 0;
        b.binding = TEXTURE_BINDING + slot;
        b.msl_texture = slot;
        b.msl_sampler = sampler < 0 ? 0 : sampler;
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
        error = std::string(STAGES[kind]) + " shader: " + spvc_context_get_last_error_string(s.ctx);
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
    if (!ready && (!toSpirv(compiler, vs, VERTEX, v, error) || !toSpirv(compiler, fs, FRAGMENT, f, error))) return false;
    Session a, b;
    if (!open(a, v, VERTEX, opt, error) || !open(b, f, FRAGMENT, opt, error)) return false;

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
        if (in.attribute < 0) extra += locationsOf(a, r.type_id);
        spvc_compiler_set_decoration(a.c, r.id, SpvDecorationLocation, in.location);
        out.inputs.push_back(in);
    }

    // What the vertex shader hands to the fragment shader: OpenGL connects it by name, Metal by number
    std::map<std::string, int> places;
    int next = 0;
    for (auto &r : ready ? std::vector<spvc_reflected_resource>() : list(a, SPVC_RESOURCE_TYPE_STAGE_OUTPUT)) {
        places[r.name] = next;
        spvc_compiler_set_decoration(a.c, r.id, SpvDecorationLocation, next);
        next += locationsOf(a, r.type_id);
    }
    for (auto &r : ready ? std::vector<spvc_reflected_resource>() : list(b, SPVC_RESOURCE_TYPE_STAGE_INPUT)) {
        auto it = places.find(r.name);
        if (it == places.end()) {
            error = std::string("the vertex shader does not write ") + r.name;
            return false;
        }
        spvc_compiler_set_decoration(b.c, r.id, SpvDecorationLocation, it->second);
    }

    if (!finish(a, VERTEX, opt, out, out.vertex, error) || !finish(b, FRAGMENT, opt, out, out.fragment, error)) return false;
    // The same calculation in two shaders must give the same depth (enchantment glint, outlines)
    size_t p = out.vertex.msl.find("[[position]]");
    if (p != std::string::npos) out.vertex.msl.replace(p, 12, "[[position, invariant]]");
    if (opt.orReverse) orReverse(out.fragment.msl);
    if (opt.mirrored) replaceAll(out.vertex.msl, "return out;", "out.gl_Position.z = out.gl_Position.w - out.gl_Position.z;\n    return out;");
    return true;
}

bool translateCompute(const std::string &src, const Options &opt, Program &out, std::string &error) {
    static thread_local shaderc_compiler_t compiler = shaderc_compiler_initialize();
    std::vector<uint32_t> w;
    Session s;
    if (!toSpirv(compiler, src, COMPUTE, w, error) || !open(s, w, COMPUTE, opt, error)) return false;
    for (int i = 0; i < 3; i++) out.local[i] = (int)spvc_compiler_get_execution_mode_argument_by_index(s.c, SpvExecutionModeLocalSize, i);
    if (!finish(s, COMPUTE, opt, out, out.vertex, error)) return false;
    // A vec3 takes 16 bytes in Metal: memory shared by a group (32 KB at most) can be too small for what fits in OpenGL
    std::string &m = out.vertex.msl;
    for (size_t i = 0; (i = m.find("threadgroup spvUnsafeArray<", i)) != std::string::npos; i++) {
        size_t f = m.find("float3", i), end = m.find_first_of("&;[", i);
        if (f < end && m[f - 1] == '<') m.insert(f, "packed_");
    }
    return true;
}

}  // namespace cm
