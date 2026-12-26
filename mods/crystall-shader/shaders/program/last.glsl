// final: everything together, onto the screen
#include "/lib/common.glsl"
#include "/lib/light.glsl"

#ifdef VSH
out vec2 uv;
flat out vec3 rayColor, rayLight;
void main() {
    gl_Position = ftransform();
    uv = gl_MultiTexCoord0.xy;
    Day day = dayFor(normalize(toWorld(sunPosition)), normalize(toWorld(shadowLightPosition)), rainStrength);
    rayColor = day.direct;
    rayLight = day.light;
}
#endif

#ifdef FSH
in vec2 uv;
flat in vec3 rayColor, rayLight;
uniform sampler2D colortex0, colortex1, colortex2, depthtex0, depthtex1;
uniform float centerDepthSmooth;
uniform mat4 gbufferPreviousModelView, gbufferPreviousProjection;
uniform vec3 previousCameraPosition;
#include "/lib/tone.glsl"
#ifdef TAA
#define SCENE colortex1
#else
#define SCENE colortex0
#endif

const bool colortex2MipmapEnabled = true;

// Smooth also where the picture is very small
vec4 soft(float lod) {
    vec2 o = exp2(lod) * 4.0 / screen * 0.5;
    return (textureLod(colortex2, uv + o, lod) + textureLod(colortex2, uv - o, lod)
        + textureLod(colortex2, uv + vec2(o.x, -o.y), lod) + textureLod(colortex2, uv + vec2(-o.x, o.y), lod)) * 0.25;
}

float far_(float depth) { return gbufferProjection[3].z / (depth * 2.0 - 1.0 + gbufferProjection[2].z); }

void main() {
    vec2 px = 1.0 / screen;
    vec3 c = texture2D(SCENE, uv).rgb;
#if SHARPEN > 0 && defined TAA
    vec3 near = textureLod(SCENE, uv + vec2(px.x, 0.0), 0.0).rgb + textureLod(SCENE, uv - vec2(px.x, 0.0), 0.0).rgb
        + textureLod(SCENE, uv + vec2(0.0, px.y), 0.0).rgb + textureLod(SCENE, uv - vec2(0.0, px.y), 0.0).rgb;
    float here = luma(c), around = luma(near) * 0.25;
    c *= clamp(1.0 + (here - around) / max(max(here, around), 0.002) * (SHARPEN == 1 ? 0.30 : 0.55), 0.75, 1.3);
#endif
#if defined DEPTH_BLUR || defined MOTION_BLUR
    float depth = texture2D(depthtex0, uv).x;
#endif
#ifdef DEPTH_BLUR
    if (depth > 0.56) {
        float focus = far_(centerDepthSmooth), here_ = far_(depth);
        float r = clamp(abs(1.0 / here_ - 1.0 / focus) * 9.0, 0.0, 1.0) * smoothstep(0.0, 1.0, abs(here_ - focus)) * viewHeight * 0.0055;
        if (r > 0.7) {
            vec3 sum = c;
            for (int i = 1; i < 14; i++) {
                float turn = float(i) * 2.39996;
                sum += textureLod(SCENE, uv + vec2(cos(turn), sin(turn)) * sqrt(float(i) / 14.0) * r * px, 0.0).rgb;
            }
            c = sum / 14.0;
        }
    }
#endif
#ifdef MOTION_BLUR
    if (depth > 0.56) {
        vec3 p = place(uv, depth);
        p += cameraPosition - previousCameraPosition;
        vec4 q = gbufferPreviousProjection * (gbufferPreviousModelView * vec4(p, 1.0));
        vec2 moved = (uv - (q.xy / q.w * 0.5 + 0.5)) * 0.4;
        moved *= min(1.0, 0.035 / max(length(moved), 0.0001));
        float noise = dither(gl_FragCoord.xy) - 0.5;
        vec3 sum = c;
        for (int i = 1; i < 6; i++) sum += textureLod(SCENE, clamp(uv + moved * ((float(i) + noise) / 5.0 - 0.6), 0.0, 1.0), 0.0).rgb;
        c = sum / 6.0;
    }
#endif
#if defined BLOOM || defined GODRAYS && defined SHADOWS && defined OVERWORLD
#ifdef GODRAYS
    vec4 small = soft(1.0);
#else
    vec4 small = textureLod(colortex2, uv, 1.0);
#endif
#endif
#ifdef BLOOM
    vec3 glow = small.rgb * 0.42 + soft(3.0).rgb * 0.34 + soft(5.0).rgb * 0.24;
    c = mix(c, glow, 0.055 + 0.05 * rainStrength + (isEyeInWater == 1 ? 0.12 : 0.0));
#endif
#if defined GODRAYS && defined SHADOWS && defined OVERWORLD
    vec3 v = normalize(place(uv, 1.0));
    float s = max(dot(v, rayLight), 0.0);
    // Low light makes the longest rays
    float air = (0.010 + 0.050 * sq(s) * s + 0.10 * pow(s, 24.0)) * (1.0 - 0.72 * smoothstep(0.15, 0.65, abs(rayLight.y)));
    c += rayColor * small.a * air * (isEyeInWater == 1 ? vec3(0.25, 0.95, 1.0) * 1.6 : vec3(1.0)) * FOG;
#endif
    // Eyes get used to the dark
    c *= mix(1.75, 1.0, inDaylight());
    c = tone(c);
    // Against bands in the sky
    c += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.0;
    gl_FragColor = vec4(c, 1.0);
}
#endif
