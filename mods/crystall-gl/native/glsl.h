// GLSL as OpenGL programs bring it → Metal shading language, with everything a program can be asked about.
// Copyright (C) 2026 Nichtpino1. GPL-3.0-or-later, see LICENSE in the repository.
#pragma once
#include <map>
#include <string>
#include <vector>

namespace glsl {

enum Base { FLOAT, INT, UINT, BOOL };

// A loose uniform. The ones of a stage are in one block of memory: off, stride and columns are places in it, -1: not in that stage
struct Uniform {
    std::string name;
    Base base = FLOAT;
    int rows = 1, cols = 1, count = 1;
    bool array = false;
    int off[2] = {-1, -1}, stride[2] = {0, 0}, column[2] = {0, 0};
    std::vector<float> start;  // uniform float x = 1.0;
};

struct Sampler {
    enum Kind { FLAT, CUBE, VOLUME, ARRAY, BUFFER };
    std::string name;
    Kind kind = FLAT;
    Base base = FLOAT;
    bool shadow = false;
    int count = 1;
    int slot[2] = {-1, -1};
};

struct Block {
    std::string name;
    int size = 0;
    int slot[2] = {-1, -1};
};

struct Input {
    std::string name;
    int location = 0, size = 4, columns = 1;
    Base base = FLOAT;
};

struct Program {
    std::string msl[2];
    std::vector<Uniform> uniforms;
    std::vector<Sampler> samplers;
    std::vector<Block> blocks;
    std::vector<Input> inputs;
    int globals[2] = {0, 0};      // size of the loose uniforms
    int globalsSlot[2] = {-1, -1};
    bool vertexId = false;        // it looks at the number of the vertex
    bool fragDepth = false;
    int outputs = 0;              // bits: the colors it writes
    bool alphaTest = false;       // it can do OpenGL's old alpha test: function constant 0 says which, cm_AlphaRef is the limit
    bool discards = false;        // it throws pixels away by itself
};

struct Options {
    std::map<std::string, int> inputs, outputs;  // glBindAttribLocation, glBindFragDataLocation
    std::map<std::string, Base> casts;           // attributes that are whole numbers in memory but not in the shader
};

// Shaders from before OpenGL 3.2 are taken too: their words are changed to the new ones
extern bool compat;

// Compiles only, for glCompileShader
bool check(const std::string &src, bool vertex, std::string &error);
bool build(const std::string &vs, const std::string &fs, const Options &opt, Program &out, std::string &error);
// The logic op of the text selection: Metal has none, so the shader does it
std::string orReverse(std::string msl);

}  // namespace glsl
