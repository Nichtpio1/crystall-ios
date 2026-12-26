// Water, and glass, ice and slime, which share its place among the programs.
#include "/lib/common.glsl"
#include "/lib/light.glsl"
#include "/lib/shadow.glsl"
#include "/lib/air.glsl"

#ifdef VSH
#define pass out
#else
#define pass in
#endif
pass vec2 uv;
pass vec2 lamp;
pass vec4 tint;
pass vec3 normal;
pass vec3 spot;
flat pass float wet;
flat pass vec3 daySun, dayLight, dayDirect, dayAmbient, dayZenith, dayHorizon, dayGlow;

#ifdef VSH
in vec4 mc_Entity;

void main() {
    uv = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lamp = clamp(((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy - 0.03125) * 1.0667, 0.0, 1.0);
    tint = gl_Color;
    vec4 view = gl_ModelViewMatrix * gl_Vertex;
    normal = toWorld(normalize(gl_NormalMatrix * gl_Normal));
    spot = (gbufferModelViewInverse * view).xyz;
    wet = int(mc_Entity.x + 0.5) == 10001 ? 1.0 : 0.0;
    gl_Position = project(view);
    Day day = dayFor(normalize(toWorld(sunPosition)), normalize(toWorld(shadowLightPosition)), rainStrength);
    daySun = day.sun;
    dayLight = day.light;
    dayDirect = day.direct;
    dayAmbient = day.ambient;
    dayZenith = day.zenith;
    dayHorizon = day.horizon;
    dayGlow = day.glow;
}
#endif

#ifdef FSH
uniform sampler2D tex, noisetex, colortex4, depthtex1;
#include "/lib/clouds.glsl"
#include "/lib/waves.glsl"

// Distance along the view of a depth
float deep(float depth) {
    float z = depth * 2.0 - 1.0;
    return (gbufferProjection[3].z) / (z + gbufferProjection[2].z);
}

vec3 onScreen(vec3 world) {
    vec4 p = gbufferProjection * vec4(mat3(gbufferModelView) * (world - gbufferModelViewInverse[3].xyz), 1.0);
    return vec3(p.xy / p.w * 0.5 + 0.5, p.w);
}

#if WATER_REFLECTION > 0
// Follows the mirrored ray over the picture. a: how sure the hit is
vec4 mirrored(vec3 from, vec3 v, float noise) {
    const int STEPS = WATER_REFLECTION == 1 ? 9 : 16;
    float stride = WATER_REFLECTION == 1 ? 1.62 : 1.33;
    float t = 0.0, hop = 0.35 + length(from) * 0.025, last = 0.0;
    for (int i = 0; i < STEPS; i++) {
        last = t;
        t += hop * (0.65 + 0.7 * noise);
        hop *= stride;
        vec3 s = onScreen(from + v * t);
        if (s.z < 0.05 || s.x < 0.0 || s.x > 1.0 || s.y < 0.0 || s.y > 1.0) break;
        float depth = textureLod(depthtex1, s.xy, 0.0).x;
        float behind = s.z - deep(depth);
        if (behind > 0.0 && depth < 1.0) {
            if (behind > (t - last) * 1.3 + 0.25) continue;
            // Closer in on the place
            for (int k = 0; k < 4; k++) {
                float middle = (last + t) * 0.5;
                vec3 m = onScreen(from + v * middle);
                if (m.z > deep(textureLod(depthtex1, m.xy, 0.0).x)) { t = middle; s = m; } else last = middle;
            }
            vec2 edge = min(s.xy, 1.0 - s.xy);
            return vec4(textureLod(colortex4, s.xy, 0.0).rgb, smoothstep(0.0, 0.07, min(edge.x * 1.5, edge.y)));
        }
    }
    return vec4(0.0);
}
#endif

/* RENDERTARGETS: 0 */
void main() {
    Day day;
    day.sun = daySun;
    day.light = dayLight;
    day.direct = dayDirect;
    day.ambient = dayAmbient;
    day.zenith = dayZenith;
    day.horizon = dayHorizon;
    day.glow = dayGlow;
    float noise = dither(gl_FragCoord.xy);
    float away = length(spot);
    vec3 v = spot / away;
    float open = inDaylight();
    float sky = lamp.y * lamp.y;

#if defined OVERWORLD
    vec3 sunShare = day.direct * smoothstep(0.0, 0.35, lamp.y) * (lamp.y > 0.01 ? shadowAt(spot, normal, noise) : vec3(0.0));
    vec3 soft = day.ambient * sky;
#elif defined NETHER
    vec3 sunShare = vec3(0.0), soft = linear(fogColor) * 0.8 + 0.1;
#else
    vec3 sunShare = vec3(0.0), soft = vec3(0.19, 0.155, 0.27) * 1.4;
#endif
    vec3 fire = vec3(1.0, 0.56, 0.27) * lamp.x * lamp.x * lamp.x;

    if (wet < 0.5) {
        vec4 c = texture2D(tex, uv) * tint;
        if (c.a < 0.02) discard;
        vec3 lit = linear(c.rgb) * (soft * (0.7 + 0.3 * normal.y) + sunShare * max(abs(dot(normal, day.light)), 0.25) + fire + 0.005 + nightVision * 0.3);
#if defined OVERWORLD
        // Glass and ice mirror the sky a little
        vec3 r = reflect(v, normal);
        float fresnel = 0.04 + 0.96 * pow(1.0 - clamp(abs(dot(v, normal)), 0.0, 1.0), 5.0);
        float shine = fresnel * sky * 0.8;
        vec3 mirror = skyAt(day, r) + sunShare * 6.0 * pow(max(dot(r, day.light), 0.0), 350.0);
        lit = mix(lit, mirror, shine);
        c.a = max(c.a, shine);
#endif
        gl_FragData[0] = vec4(throughAir(lit, day, spot, open), c.a);
        return;
    }

    bool below = isEyeInWater == 1;
    vec3 world = spot + cameraPosition;
    float flatness = abs(normal.y);
    // How large a pixel is on the water: flat views stretch it
    float pixel = away * 1.4 / viewHeight / max(abs(dot(v, normal)), 0.06);
    vec3 wave = flatness > 0.3 ? waveSlope(world.xz, pixel, WATER_WAVES * (1.0 + 0.7 * rainStrength)) : vec3(0.0, 0.0, 0.03);
    vec3 n = normalize(vec3(-wave.x, 1.0, -wave.y));
    if (flatness < 0.3) {
        // Falling water
        vec2 f = textureLod(noisetex, vec2(dot(world.xz, vec2(1.0, 1.0)), world.y * 0.35 + frameTimeCounter * 1.4) * 0.14, 0.0).ba - 0.5;
        n = normalize(normal + (normal.yxz * f.x + vec3(0.0, f.y, 0.0)) * 0.55);
    }
    if (dot(n, v) > 0.0 != below && flatness > 0.3) n = normalize(n - v * (dot(n, v) + (below ? -0.02 : 0.02)));
    vec3 facing = below ? -n : n;
    float seen = clamp(-dot(v, facing), 0.0, 1.0);

    // What lies behind, bent by the waves
    vec2 at = gl_FragCoord.xy / screen;
    float depth = textureLod(depthtex1, at, 0.0).x;
    float gap = max(deep(depth) - deep(gl_FragCoord.z), 0.0);
    vec2 push = (mat3(gbufferModelView) * (n - (flatness > 0.3 ? vec3(0.0, 1.0, 0.0) : normal))).xy * clamp(gap * 0.32, 0.0, 0.7) / (1.0 + away * 0.16);
    push *= vec2(gbufferProjection[0].x, gbufferProjection[1].y) * 0.5;
    vec2 bent = clamp(at + push, 0.001, 0.999);
    float bentDepth = textureLod(depthtex1, bent, 0.0).x;
    if (bentDepth < gl_FragCoord.z) {  // that is in front of the water
        bent = at;
        bentDepth = depth;
    }
    vec3 ground = textureLod(colortex4, bent, 0.0).rgb;

    vec3 c;
    if (below) {
        // From below: a round window to the sky, the rest is a mirror
        float s2 = 1.7769 * (1.0 - seen * seen);
        float window = 1.0 - smoothstep(0.86, 1.0, s2);
        vec3 out_ = refract(v, facing, 1.333);
        vec3 above = bentDepth < 1.0 ? ground : ground;
        if (window > 0.0 && bentDepth >= 1.0) above = cloudsFlat(day, cameraPosition, out_, skyAt(day, out_), rainStrength);
        above += sunShare * 9.0 * pow(max(dot(out_, day.light), 0.0), 220.0) * window;
        vec3 deepc = waterFar(day, max(open, 0.05));
        vec3 r = reflect(v, facing);
#if WATER_REFLECTION > 0
        vec4 m = mirrored(spot, r, noise);
        deepc = mix(deepc, m.rgb, m.a * 0.8);
#endif
        c = mix(deepc, above * vec3(0.80, 0.95, 0.97), window * 0.97);
        c = throughAir(c, day, spot, open);
        gl_FragData[0] = vec4(c, 1.0);
        return;
    }

    // Into the water: red goes first, then green. Biomes tint it
    vec3 biome = linear(tint.rgb);
    biome /= max(max(biome.r, biome.g), max(biome.b, 0.05));
    vec3 take = (vec3(0.46, 0.115, 0.082) + (1.0 - biome) * vec3(0.05, 0.12, 0.10)) / WATER_CLEAR;
    vec3 behind = place(bent, bentDepth);
    float path = bentDepth >= 1.0 ? 60.0 : length(behind - spot);
#ifdef WATER_CAUSTICS
#if defined OVERWORLD
    if (path < 24.0 && away < 60.0) {
        float down = max(spot.y - behind.y, 0.0);
        float l = caustics((behind + cameraPosition).xz + day.light.xz * down);
        ground *= mix(1.0, l, clamp(luma(sunShare) * 0.24, 0.0, 0.85) * smoothstep(0.0, 0.9, down) * (1.0 - smoothstep(12.0, 24.0, path)) * (1.0 - smoothstep(35.0, 60.0, away)));
    }
#endif
#endif
    vec3 keep = exp(-take * path);
    vec3 body = biome * vec3(0.020, 0.088, 0.102) + vec3(0.0, 0.012, 0.014);
    vec3 glowing = body * (soft * 0.85 + sunShare * 0.30 * (0.35 + 0.65 * max(day.light.y, 0.0)) + fire * 0.6 + 0.004 + nightVision * 0.25);
    // Light shines through the crests towards the viewer
    float crest = clamp(length(wave.xy) * 2.2, 0.0, 1.0) * sq(max(dot(v, day.light), 0.0));
    glowing += biome * vec3(0.03, 0.17, 0.14) * sunShare * crest * 0.28;
    c = ground * keep + glowing * (1.0 - keep);

    // What the water mirrors
    // Seen flat, the backs of the waves are hidden behind their crests: the mirror is calmer than the water
    vec3 calm = flatness > 0.3 ? normalize(vec3(-wave.x, mix(2.6, 1.2, seen), -wave.y)) : facing;
    vec3 r = reflect(v, calm);
    if (flatness > 0.3) r.y = abs(r.y);
    float fresnel = 0.02 + 0.98 * pow(1.0 - seen, 5.0) / (1.0 + 5.0 * wave.z);
#if defined OVERWORLD
    vec3 mirror = cloudsFlat(day, world, r, skyAt(day, r), rainStrength) * smoothstep(0.1, 0.8, lamp.y);
    mirror = mix(vec3(luma(soft)) * 0.02, mirror, smoothstep(0.05, 0.7, lamp.y));
#elif defined NETHER
    vec3 mirror = linear(fogColor);
#else
    vec3 mirror = vec3(0.04, 0.025, 0.07);
#endif
#if WATER_REFLECTION > 0
    if (fresnel > 0.03) {
        vec4 m = mirrored(spot, r, noise);
        mirror = mix(mirror, m.rgb, m.a);
    }
#endif
    c = mix(c, mirror, fresnel);

    // The sun on the waves (GGX)
#if defined OVERWORLD
    float a2 = sq(sq(0.075) + sq(wave.z) * 2.0 + 0.0008 * rainStrength);
    a2 = max(a2, 0.00004);
    vec3 half_ = normalize(day.light - v);
    float nh = max(dot(facing, half_), 0.0), nl = max(dot(facing, day.light), 0.0);
    float sparkle = a2 / (3.1416 * sq(nh * nh * (a2 - 1.0) + 1.0)) * nl / (4.0 * max(nl, seen) + 0.1);
    sparkle *= 0.02 + 0.98 * pow(1.0 - max(dot(half_, -v), 0.0), 5.0);
    c += sunShare * min(sparkle, 12.0);
#endif
    // A thin bright line where the water meets the land
    if (flatness > 0.3) {
        float shore = 1.0 - smoothstep(0.0, 0.32, path);
        float lace = textureLod(noisetex, world.xz * 0.045 + frameTimeCounter * 0.006, 0.0).g;
        c += (soft * 0.35 + sunShare * 0.16) * shore * smoothstep(0.35, 0.75, lace) * 0.5;
    } else {
        float lace = textureLod(noisetex, vec2(dot(world.xz, vec2(1.0)) * 0.12, world.y * 0.03 + frameTimeCounter * 0.09), 0.0).g;
        c += (soft * 0.5 + sunShare * 0.18) * smoothstep(0.45, 0.8, lace) * 0.5;
    }
    gl_FragData[0] = vec4(throughAir(c, day, spot, open), 1.0);
}
#endif
