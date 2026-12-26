// GLSL as Minecraft and shader packs write it for OpenGL -> SPIR-V that Vulkan takes.
#pragma once
#include <cstdint>
#include <string>
#include <vector>

namespace cv {

struct Attribute {
    std::string name;
    int format;  // MTLVertexFormat: the numbers the Java side uses everywhere
    int offset;
};

// Something a shader reads from outside. Both shaders of a pipeline share one list, the position is the binding.
struct Slot {
    enum Kind { UNIFORM, STORAGE, TEXTURE, TEXEL, IMAGE };
    enum Shape { FLAT, CUBE, VOLUME, LINE };
    std::string name;
    int kind = UNIFORM;
    int shape = FLAT;
    int stages = 0;       // 1 vertex, 2 fragment, 4 compute
    int size = 0;         // bytes of a uniform block
    bool compare = false; // a shadow sampler
};

struct Input {
    int location;
    int attribute;  // index into the vertex format, -1: not in it
    int type;       // 0 float, 1 int, 2 uint
};

struct Program {
    std::vector<uint32_t> code[2];  // vertex and fragment, or only a compute shader
    std::vector<Slot> slots;
    std::vector<Input> inputs;
    int local[3] = {1, 1, 1};
};

bool translate(const std::string &vs, const std::string &fs, const std::vector<Attribute> &attrs, bool points, Program &out, std::string &error);
bool translateCompute(const std::string &src, Program &out, std::string &error);

}  // namespace cv
