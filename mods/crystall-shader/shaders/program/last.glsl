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
uniform sampler2D colortex0, colortex1, colortex7, depthtex0, noisetex;
uniform float centerDepthSmooth;
uniform mat4 gbufferPreviousModelView, gbufferPreviousProjection;
uniform vec3 previousCameraPosition;
#include "/lib/tone.glsl"
#ifdef WATER_DROPS
#include "/lib/drops.glsl"
#endif
#ifdef TAA
#define SCENE colortex1
#else
#define SCENE colortex0
#endif

float far_(float depth) { return gbufferProjection[3].z / (depth * 2.0 - 1.0 + gbufferProjection[2].z); }

void main() {
    vec2 px = 1.0 / screen;
    vec2 at = uv;
    float shade = 1.0;
#ifdef WATER_DROPS
    float much = isEyeInWater == 0 ? dripping : 0.0;
#ifdef OVERWORLD
    if (rainfall > 0.05 && isEyeInWater == 0) much = max(much, rainfall * 0.42 * inDaylight() * smoothstep(0.05, 0.75, gbufferModelViewInverse[2].y * -1.0));
#endif
    if (much > 0.015) {
        vec2 p = vec2(uv.x * viewWidth / viewHeight, uv.y);
        vec4 d = dropsAt(p, much);
        // The first moment all of the water runs off
        float sheet = smoothstep(0.55, 1.0, dripping);
        if (sheet > 0.0) d.xy += (textureLod(noisetex, p * vec2(0.55, 0.22) + vec2(0.0, frameTimeCounter * 0.35), 0.0).ba - 0.5) * 0.075 * sheet;
        at = clamp(uv + d.xy * vec2(viewHeight / viewWidth, 1.0), 0.001, 0.999);
        shade = d.w;
    }
#endif
    vec3 c = textureLod(SCENE, at, 0.0).rgb;
#if SHARPEN > 0 && defined TAA
    vec3 near = textureLod(SCENE, at + vec2(px.x, 0.0), 0.0).rgb + textureLod(SCENE, at - vec2(px.x, 0.0), 0.0).rgb
        + textureLod(SCENE, at + vec2(0.0, px.y), 0.0).rgb + textureLod(SCENE, at - vec2(0.0, px.y), 0.0).rgb;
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
    vec4 small = textureLod(colortex7, uv, 0.0);
#endif
#ifdef BLOOM
    c = mix(c, small.rgb, 0.055 + 0.05 * rainStrength + (isEyeInWater == 1 ? 0.12 : 0.0));
#endif
#if defined GODRAYS && defined SHADOWS && defined OVERWORLD
    vec3 v = normalize(place(uv, 1.0));
    float s = max(dot(v, rayLight), 0.0);
    // Low light makes the longest rays
    float air = (0.010 + 0.050 * sq(s) * s + 0.10 * pow(s, 24.0)) * (1.0 - 0.72 * smoothstep(0.15, 0.65, abs(rayLight.y)));
    c += rayColor * small.a * air * (isEyeInWater == 1 ? vec3(0.25, 0.95, 1.0) * 1.6 : vec3(1.0)) * FOG;
#endif
    c *= shade;
    // Eyes get used to the dark
    c *= mix(1.75, 1.0, inDaylight());
    c = tone(c);
    // Against bands in the sky
    c += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.0;
    gl_FragColor = vec4(c, 1.0);
}
#endif
