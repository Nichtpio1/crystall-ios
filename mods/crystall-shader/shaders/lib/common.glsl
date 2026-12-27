#include "/lib/settings.glsl"

/*
const int colortex0Format = R11F_G11F_B10F;
const int colortex1Format = R11F_G11F_B10F;
const int colortex2Format = RGBA16F;
const int colortex3Format = RGBA16F;
const int colortex4Format = R11F_G11F_B10F;
const int colortex5Format = R8;
const int colortex6Format = RG8;
const int colortex7Format = RGBA16F;
*/
const bool colortex1Clear = false;
const bool colortex2Clear = false;
const bool colortex3Clear = false;
const bool colortex4Clear = false;
const bool colortex5Clear = false;
const bool colortex7Clear = false;
const bool shadowHardwareFiltering = true;
const float sunPathRotation = -35.0;
const float shadowIntervalSize = 4.0;
const float shadowDistanceRenderMul = 1.0;
const float ambientOcclusionLevel = 1.0;
const float eyeBrightnessHalflife = 6.0;
const float centerDepthHalflife = 1.0;
const float wetnessHalflife = 60.0;
const float drynessHalflife = 1200.0;

uniform mat4 gbufferModelView, gbufferModelViewInverse, gbufferProjection, gbufferProjectionInverse;
uniform vec3 cameraPosition, sunPosition, shadowLightPosition, fogColor, skyColor;
uniform float viewWidth, viewHeight, frameTimeCounter, rainStrength, wetness, far, nightVision, blindness, screenBrightness;
uniform int frameCounter, isEyeInWater, moonPhase, worldTime;
uniform ivec2 eyeBrightnessSmooth;
uniform float dripping, rainfall, puddles; // shaders.properties

#define screen vec2(viewWidth, viewHeight)
// The size of the finished picture. In Crystall the world can be smaller than that
#ifdef CRYSTALL_LARGE
uniform vec2 crystallLarge;
#define finished crystallLarge
// Textures as sharp as if the world had the full size
#define FINER log2(viewWidth / crystallLarge.x)
#else
#define finished screen
#define FINER 0.0
#endif

float sq(float x) { return x * x; }
vec3 sq(vec3 x) { return x * x; }
float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

// Textures and Minecraft's colours to light and back
vec3 linear(vec3 c) { return c * (c * (c * 0.305306 + 0.682171) + 0.012523); }

// The pattern Jorge Jimenez showed: neighbours differ evenly
float dither(vec2 pixel) {
#ifdef TAA
    pixel += 5.588238 * float(frameCounter % 32);
#endif
    return fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
}

// The same sixteen numbers in every square of 4 x 4: whoever adds up such a square has no noise left
float tiled(vec2 pixel) {
    vec2 a = floor(pixel), b = floor(a * 0.5);
    float n = fract(b.x * 0.5 + b.y * b.y * 0.75) * 0.25 + fract(a.x * 0.5 + a.y * a.y * 0.75) + 0.03125;
#ifdef TAA
    n += 0.0625 * fract(0.618034 * float(frameCounter % 32));
#endif
    return n;
}

// With TAA every frame looks half a pixel further
vec2 jitter() {
#ifdef TAA
#ifdef CRYSTALL_LARGE
    // Fewer pixels have to look at more places
    if (crystallLarge.x > viewWidth + 0.5) return (fract(float(frameCounter % 32) * vec2(0.7548777, 0.5698403) + 0.5) * 2.0 - 1.0) / screen;
#endif
    int i = frameCounter % 8;
    vec2 j = i < 4
        ? (i < 2 ? (i == 0 ? vec2(0.0, -0.1667) : vec2(-0.25, 0.1667)) : (i == 2 ? vec2(0.25, -0.3889) : vec2(-0.375, -0.0556)))
        : (i < 6 ? (i == 4 ? vec2(0.125, 0.2778) : vec2(-0.125, -0.2778)) : (i == 6 ? vec2(0.375, 0.0556) : vec2(-0.4375, 0.3889)));
    return j * 2.0 / screen;
#else
    return vec2(0.0);
#endif
}

vec4 project(vec4 view) {
    vec4 p = gl_ProjectionMatrix * view;
    p.xy += jitter() * p.w;
    return p;
}

// A pixel and its depth to the place in the world, seen from the camera
vec3 place(vec2 uv, float depth) {
    vec3 ndc = vec3(uv, depth) * 2.0 - 1.0;
    ndc.xy -= jitter();
    vec4 v = gbufferProjectionInverse * vec4(ndc, 1.0);
    return mat3(gbufferModelViewInverse) * (v.xyz / v.w) + gbufferModelViewInverse[3].xyz;
}

vec3 toWorld(vec3 viewDirection) { return mat3(gbufferModelViewInverse) * viewDirection; }

float inDaylight() { return clamp(float(eyeBrightnessSmooth.y) / 180.0, 0.0, 1.0); }
