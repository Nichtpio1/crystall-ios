// GLSL → SPIR-V → Metal shading language, for a vertex and a fragment shader that belong together, or a compute shader.
#pragma once
#include <cstdint>
#include <string>
#include <vector>

namespace cm {

struct Attribute {
    std::string name;
    int format;  // MTLVertexFormat
    int offset;
    int slot = 0;       // which vertex buffer it comes from
    int location = -1;  // for ready-made SPIR-V: its number in the shader
};

struct Texture {
    enum Kind { FLAT, CUBE, VOLUME, DEPTH, IMAGE };  // IMAGE: a compute shader writes into it
    std::string name;
    Kind kind;
    int sampler = -1;  // its sampler index; -1: the shader has the sampler built in, or needs none
};

struct Shader {
    std::string msl;
    std::vector<std::string> buffers;   // uniform blocks; the position is the buffer index
    std::vector<Texture> textures;      // samplers; the position is the texture index
};

struct Input {
    int location;
    int attribute;  // index into the vertex format, -1: not in it
    bool isInt, isUint;
};

struct Program {
    Shader vertex, fragment;
    std::vector<Input> inputs;
    bool push = false;  // it reads push constants
    int local[3] = {1, 1, 1};  // of a compute shader (in vertex): how many run together
};

struct Options {
    bool points = false;
    bool orReverse = false;  // logic op of the text selection: Metal has none, so the shader does it
    bool zeroToOne = false;  // the shaders write a depth of 0..1 already
    bool mirrored = false;   // turn that depth round: 1 becomes 0
    int pushSlot = 0;        // buffer index of the push constants
    // Minecraft 26.3 and later bring SPIR-V: everything is connected by number, these are the names of the bindings
    std::vector<uint32_t> spirv[2];
    std::vector<std::string> bindings;
};

bool translate(const std::string &vs, const std::string &fs, const std::vector<Attribute> &attrs, const Options &opt,
               Program &out, std::string &error);
bool translateCompute(const std::string &src, const Options &opt, Program &out, std::string &error);

}  // namespace cm
