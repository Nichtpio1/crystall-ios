// The Java side speaks in Metal's numbers (it was written for Metal first); these are the same things in Vulkan.
#pragma once
#include "base.h"

struct Pixel {
    VkFormat format;
    int bytes;
};

inline Pixel pixelFormat(int f) {
    switch (f) {
        case 10: return {VK_FORMAT_R8_UNORM, 1};
        case 12: return {VK_FORMAT_R8_SNORM, 1};
        case 13: return {VK_FORMAT_R8_UINT, 1};
        case 14: return {VK_FORMAT_R8_SINT, 1};
        case 20: return {VK_FORMAT_R16_UNORM, 2};
        case 22: return {VK_FORMAT_R16_SNORM, 2};
        case 23: return {VK_FORMAT_R16_UINT, 2};
        case 24: return {VK_FORMAT_R16_SINT, 2};
        case 25: return {VK_FORMAT_R16_SFLOAT, 2};
        case 30: return {VK_FORMAT_R8G8_UNORM, 2};
        case 32: return {VK_FORMAT_R8G8_SNORM, 2};
        case 33: return {VK_FORMAT_R8G8_UINT, 2};
        case 34: return {VK_FORMAT_R8G8_SINT, 2};
        case 53: return {VK_FORMAT_R32_UINT, 4};
        case 54: return {VK_FORMAT_R32_SINT, 4};
        case 55: return {VK_FORMAT_R32_SFLOAT, 4};
        case 60: return {VK_FORMAT_R16G16_UNORM, 4};
        case 62: return {VK_FORMAT_R16G16_SNORM, 4};
        case 63: return {VK_FORMAT_R16G16_UINT, 4};
        case 64: return {VK_FORMAT_R16G16_SINT, 4};
        case 65: return {VK_FORMAT_R16G16_SFLOAT, 4};
        case 72: return {VK_FORMAT_R8G8B8A8_SNORM, 4};
        case 73: return {VK_FORMAT_R8G8B8A8_UINT, 4};
        case 74: return {VK_FORMAT_R8G8B8A8_SINT, 4};
        case 80: return {VK_FORMAT_B8G8R8A8_UNORM, 4};
        case 90: return {VK_FORMAT_A2B10G10R10_UNORM_PACK32, 4};
        case 92: return {VK_FORMAT_B10G11R11_UFLOAT_PACK32, 4};
        case 93: return {VK_FORMAT_E5B9G9R9_UFLOAT_PACK32, 4};
        case 103: return {VK_FORMAT_R32G32_UINT, 8};
        case 104: return {VK_FORMAT_R32G32_SINT, 8};
        case 105: return {VK_FORMAT_R32G32_SFLOAT, 8};
        case 110: return {VK_FORMAT_R16G16B16A16_UNORM, 8};
        case 112: return {VK_FORMAT_R16G16B16A16_SNORM, 8};
        case 113: return {VK_FORMAT_R16G16B16A16_UINT, 8};
        case 114: return {VK_FORMAT_R16G16B16A16_SINT, 8};
        case 115: return {VK_FORMAT_R16G16B16A16_SFLOAT, 8};
        case 123: return {VK_FORMAT_R32G32B32A32_UINT, 16};
        case 124: return {VK_FORMAT_R32G32B32A32_SINT, 16};
        case 125: return {VK_FORMAT_R32G32B32A32_SFLOAT, 16};
        case 250: return {VK_FORMAT_D16_UNORM, 2};
        case 252: return {VK_FORMAT_D32_SFLOAT, 4};
        default: return {VK_FORMAT_R8G8B8A8_UNORM, 4};
    }
}

// Something every phone can draw into, for formats that this one cannot
inline VkFormat drawable(VkFormat f) {
    switch (f) {
        case VK_FORMAT_R16_UNORM: case VK_FORMAT_R16_SNORM: case VK_FORMAT_R8_SNORM: return VK_FORMAT_R16_SFLOAT;
        case VK_FORMAT_R16G16_UNORM: case VK_FORMAT_R16G16_SNORM: case VK_FORMAT_R8G8_SNORM: return VK_FORMAT_R16G16_SFLOAT;
        case VK_FORMAT_D32_SFLOAT: return VK_FORMAT_X8_D24_UNORM_PACK32;
        default: return VK_FORMAT_R16G16B16A16_SFLOAT;
    }
}

inline VkFormat vertexFormat(int f) {
    static const VkFormat T[54] = {
        VK_FORMAT_UNDEFINED, VK_FORMAT_R8G8_UINT, VK_FORMAT_R8G8B8A8_UINT, VK_FORMAT_R8G8B8A8_UINT,
        VK_FORMAT_R8G8_SINT, VK_FORMAT_R8G8B8A8_SINT, VK_FORMAT_R8G8B8A8_SINT,
        VK_FORMAT_R8G8_UNORM, VK_FORMAT_R8G8B8A8_UNORM, VK_FORMAT_R8G8B8A8_UNORM,
        // Three bytes are hardly supported anywhere; Minecraft leaves room for the fourth one
        VK_FORMAT_R8G8_SNORM, VK_FORMAT_R8G8B8A8_SNORM, VK_FORMAT_R8G8B8A8_SNORM,
        VK_FORMAT_R16G16_UINT, VK_FORMAT_R16G16B16A16_UINT, VK_FORMAT_R16G16B16A16_UINT,
        VK_FORMAT_R16G16_SINT, VK_FORMAT_R16G16B16A16_SINT, VK_FORMAT_R16G16B16A16_SINT,
        VK_FORMAT_R16G16_UNORM, VK_FORMAT_R16G16B16A16_UNORM, VK_FORMAT_R16G16B16A16_UNORM,
        VK_FORMAT_R16G16_SNORM, VK_FORMAT_R16G16B16A16_SNORM, VK_FORMAT_R16G16B16A16_SNORM,
        VK_FORMAT_R16G16_SFLOAT, VK_FORMAT_R16G16B16A16_SFLOAT, VK_FORMAT_R16G16B16A16_SFLOAT,
        VK_FORMAT_R32_SFLOAT, VK_FORMAT_R32G32_SFLOAT, VK_FORMAT_R32G32B32_SFLOAT, VK_FORMAT_R32G32B32A32_SFLOAT,
        VK_FORMAT_R32_SINT, VK_FORMAT_R32G32_SINT, VK_FORMAT_R32G32B32_SINT, VK_FORMAT_R32G32B32A32_SINT,
        VK_FORMAT_R32_UINT, VK_FORMAT_R32G32_UINT, VK_FORMAT_R32G32B32_UINT, VK_FORMAT_R32G32B32A32_UINT,
        VK_FORMAT_UNDEFINED, VK_FORMAT_UNDEFINED, VK_FORMAT_UNDEFINED, VK_FORMAT_UNDEFINED, VK_FORMAT_UNDEFINED,
        VK_FORMAT_R8_UINT, VK_FORMAT_R8_SINT, VK_FORMAT_R8_UNORM, VK_FORMAT_R8_SNORM,
        VK_FORMAT_R16_UINT, VK_FORMAT_R16_SINT, VK_FORMAT_R16_UNORM, VK_FORMAT_R16_SNORM, VK_FORMAT_R16_SFLOAT};
    return f > 0 && f < 54 && T[f] ? T[f] : VK_FORMAT_R32G32B32A32_SFLOAT;
}

inline VkBlendFactor blendFactor(int f) {
    static const VkBlendFactor T[15] = {
        VK_BLEND_FACTOR_ZERO, VK_BLEND_FACTOR_ONE, VK_BLEND_FACTOR_SRC_COLOR, VK_BLEND_FACTOR_ONE_MINUS_SRC_COLOR, VK_BLEND_FACTOR_SRC_ALPHA,
        VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA, VK_BLEND_FACTOR_DST_COLOR, VK_BLEND_FACTOR_ONE_MINUS_DST_COLOR, VK_BLEND_FACTOR_DST_ALPHA,
        VK_BLEND_FACTOR_ONE_MINUS_DST_ALPHA, VK_BLEND_FACTOR_SRC_ALPHA_SATURATE, VK_BLEND_FACTOR_CONSTANT_COLOR,
        VK_BLEND_FACTOR_ONE_MINUS_CONSTANT_COLOR, VK_BLEND_FACTOR_CONSTANT_ALPHA, VK_BLEND_FACTOR_ONE_MINUS_CONSTANT_ALPHA};
    return f >= 0 && f < 15 ? T[f] : VK_BLEND_FACTOR_ONE;
}

inline VkColorComponentFlags writeMask(int m) {
    return (m & 8 ? VK_COLOR_COMPONENT_R_BIT : 0) | (m & 4 ? VK_COLOR_COMPONENT_G_BIT : 0) | (m & 2 ? VK_COLOR_COMPONENT_B_BIT : 0) | (m & 1 ? VK_COLOR_COMPONENT_A_BIT : 0);
}
