// GLSL → SPIR-V → Metal shading language, for a vertex and a fragment shader that belong together.
#pragma once
#include <string>
#include <vector>

namespace cm {

struct Attribute {
    std::string name;
    int format;  // MTLVertexFormat
    int offset;
};

struct Texture {
    enum Kind { FLAT, CUBE, VOLUME, DEPTH };
    std::string name;
    Kind kind;
};

struct Shader {
    std::string msl;
    std::vector<std::string> buffers;   // uniform blocks; the position is the buffer index
    std::vector<Texture> textures;      // samplers; the position is the texture and sampler index
};

struct Input {
    int location;
    int attribute;  // index into the vertex format, -1: not in it
    bool isInt, isUint;
};

struct Program {
    Shader vertex, fragment;
    std::vector<Input> inputs;
};

struct Options {
    bool points = false;
    bool orReverse = false;  // logic op of the text selection: Metal has none, so the shader does it
};

bool translate(const std::string &vs, const std::string &fs, const std::vector<Attribute> &attrs, const Options &opt,
               Program &out, std::string &error);

}  // namespace cm
