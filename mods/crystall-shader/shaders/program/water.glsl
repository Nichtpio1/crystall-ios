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
flat pass float what;   // 1: water, 2: ice, 0: glass and the like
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
    int kind = int(mc_Entity.x + 0.5);
    what = kind == 10001 ? 1.0 : kind == 10010 ? 2.0 : 0.0;
    // The surface itself goes up and down a little. Full blocks have water above them and stay
    vec3 at = spot + cameraPosition;
    float high = fract(at.y + 0.001);
    if (what == 1.0 && high > 0.02) {
        spot.y += (sin(at.x * 0.83 + frameTimeCounter * 1.55) + sin(at.z * 0.97 - frameTimeCounter * 1.27) + sin((at.x + at.z) * 0.41 + frameTimeCounter * 0.9)) * 0.021 * min(WATER_WAVES, 1.5) * min(high * 2.0, 1.0);
        view = gbufferModelView * vec4(spot, 1.0);
    }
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

#define DEPTHS depthtex1
#define SCENERY colortex4
#include "/lib/mirror.glsl"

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

    if (what != 1.0) {
        vec4 c = texture2D(tex, uv, FINER) * tint;
        if (c.a < 0.02) discard;
        vec3 lit = linear(c.rgb) * (soft * (0.7 + 0.3 * normal.y) + sunShare * max(abs(dot(normal, day.light)), 0.25) + fire + 0.005 + nightVision * 0.3);
        vec3 n = normal;
        float shine;
        if (what == 2.0) {
            // Ice: almost even, and a mirror when one looks along it
            vec3 world = spot + cameraPosition;
            bool flat_ = abs(n.y) > 0.5, across = abs(n.x) > 0.5;
            vec2 at = flat_ ? world.xz : across ? world.zy : world.xy;
            vec2 b = (textureLod(noisetex, at * 0.041, 0.0).ba + textureLod(noisetex, at.yx * 0.013, 0.0).ab - 1.0) * 0.055;
#if defined OVERWORLD && defined RAIN_PUDDLES
            if (n.y > 0.5 && rainfall > 0.02 && away < 30.0) b += rings(at) * rainfall * sky * 0.4;
#endif
            n = normalize(n + (flat_ ? vec3(b.x, 0.0, b.y) : across ? vec3(0.0, b.y, b.x) : vec3(b.x, b.y, 0.0)));
            shine = 0.13 + 0.85 * pow(1.0 - clamp(abs(dot(v, n)), 0.0, 1.0), 3.2);
        } else {
            shine = 0.04 + 0.96 * pow(1.0 - clamp(abs(dot(v, n)), 0.0, 1.0), 5.0);
        }
        vec3 r = reflect(v, dot(v, n) > 0.0 ? -n : n);
#if defined OVERWORLD
        vec3 mirror = what == 2.0 ? cloudsFlat(day, cameraPosition, r, skyAt(day, r), rainStrength) : skyAt(day, r);
        mirror = mirror * sky + sunShare * 5.0 * pow(max(dot(r, day.light), 0.0), 380.0);
#elif defined NETHER
        vec3 mirror = linear(fogColor);
#else
        vec3 mirror = vec3(0.04, 0.025, 0.07);
#endif
#if WATER_REFLECTION > 0
        if (shine > 0.075) {
            vec4 m = mirrored(spot, r, noise);
            mirror = mix(mirror, m.rgb, m.a);
        }
#endif
        // First the glass covers what is behind it, then the mirror covers both
        float cover = 1.0 - (1.0 - c.a) * (1.0 - shine);
        lit = (lit * c.a * (1.0 - shine) + mirror * shine) / cover;
        gl_FragData[0] = vec4(throughAir(lit, day, spot, open), cover);
        return;
    }

    bool below = isEyeInWater == 1;
    vec3 world = spot + cameraPosition;
    float flatness = abs(normal.y);
    // How large a pixel is on the water: flat views stretch it
    float pixel = away * 1.4 / viewHeight / max(abs(dot(v, normal)), 0.06);
    vec3 wave = flatness > 0.3 ? waveSlope(world.xz, pixel, WATER_WAVES * (1.0 + 0.7 * rainStrength)) : vec3(0.0, 0.0, 0.03);
    if (rainfall > 0.02 && flatness > 0.3 && away < 40.0) wave.xy += rings(world.xz) * rainfall * sky * (1.0 - away / 40.0);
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
        vec3 above = ground;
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

    // Into the water: red goes first, then green. Biomes tint it, but no water is ink: the tint counts for a part only
    vec3 biome = linear(tint.rgb);
    biome = mix(vec3(1.0), biome / max(luma(biome) * 1.6 + 0.06, 0.05), 0.30);
    vec3 take = vec3(0.36, 0.088, 0.062) / (max(biome, 0.4) * WATER_CLEAR);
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
    vec3 body = biome * vec3(0.012, 0.098, 0.118);
    vec3 glowing = body * (soft * 0.85 + sunShare * 0.30 * (0.35 + 0.65 * max(day.light.y, 0.0)) + fire * 0.6 + 0.004 + nightVision * 0.25);
    // Light shines through the crests towards the viewer
    float crest = clamp(length(wave.xy) * 2.2, 0.0, 1.0) * sq(max(dot(v, day.light), 0.0));
    glowing += biome * vec3(0.03, 0.20, 0.17) * sunShare * crest * 0.36;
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
    // Foam: a fine line where the water meets the land, and small waves that run towards it
    vec3 white = soft * 0.55 + sunShare * 0.24;
    if (flatness > 0.3) {
        if (path < 1.6) {
            float lace = textureLod(noisetex, world.xz * 0.113 + vec2(0.012, 0.007) * frameTimeCounter, 0.0).g;
            float lace2 = textureLod(noisetex, world.zx * 0.171 - vec2(0.009, 0.013) * frameTimeCounter, 0.0).g;
            float line = 1.0 - smoothstep(0.03, 0.26, path + (lace - 0.5) * 0.16);
            float runs = smoothstep(0.80, 1.0, sin(path * 7.5 + frameTimeCounter * 1.3 + lace2 * 5.0)) * (1.0 - smoothstep(0.35, 1.6, path));
            c = mix(c, white, clamp(line * 0.75 + runs * smoothstep(0.45, 0.8, lace) * 0.45, 0.0, 0.85));
        }
    } else {
        float lace = textureLod(noisetex, vec2(dot(world.xz, vec2(1.0)) * 0.12, world.y * 0.03 + frameTimeCounter * 0.09), 0.0).g;
        c = mix(c, white, smoothstep(0.45, 0.85, lace) * 0.55);
    }
    gl_FragData[0] = vec4(throughAir(c, day, spot, open), 1.0);
}
#endif
