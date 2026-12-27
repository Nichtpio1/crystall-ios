// deferred1: the sky behind the world, dark corners, and the distance. A copy is for the water to look at.
#include "/lib/common.glsl"
#include "/lib/light.glsl"
#include "/lib/air.glsl"

#ifdef VSH
out vec2 uv;
flat out vec3 daySun, dayLight, dayDirect, dayAmbient, dayZenith, dayHorizon, dayGlow;
void main() {
    gl_Position = ftransform();
    uv = gl_MultiTexCoord0.xy;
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
in vec2 uv;
flat in vec3 daySun, dayLight, dayDirect, dayAmbient, dayZenith, dayHorizon, dayGlow;
uniform sampler2D colortex0, colortex3, colortex5, colortex6, depthtex0, noisetex;
#include "/lib/waves.glsl"
#if defined SHINY_BLOCKS || defined RAIN_PUDDLES
#define MIRRORS
#define DEPTHS depthtex0
#define SCENERY colortex0
#include "/lib/clouds.glsl"
#include "/lib/mirror.glsl"

// What a solid block mirrors. it.x: its side and how much (solid.glsl), it.y: light of the sky
vec3 shining(vec3 c, vec2 it, vec3 p, Day day) {
    float code = floor(it.x * 255.0 + 0.5) - 1.0;
    float side = mod(code, 6.0), much = floor(code / 6.0) / 41.0;
    vec3 n = side < 1.5 ? vec3(0.0, 1.0 - 2.0 * side, 0.0) : side < 3.5 ? vec3(5.0 - 2.0 * side, 0.0, 0.0) : vec3(0.0, 0.0, 9.0 - 2.0 * side);
    vec3 world = p + cameraPosition, v = normalize(p);
    // Nothing is quite even
    vec2 at = side < 1.5 ? world.xz : side < 3.5 ? world.zy : world.xy;
    // Snow has this much to itself (solid.glsl). It is grainy, so what it mirrors is soft
    bool grainy = abs(much * 41.0 - 21.0) < 0.5;
    vec2 b = (textureLod(noisetex, at * 0.037, 0.0).ba - 0.5) * 0.05;
    if (grainy) b += (textureLod(noisetex, at * 0.23 + 0.5, 0.0).ba - 0.5) * 0.09;
#if defined OVERWORLD && defined RAIN_PUDDLES
    if (side < 0.5 && rainfall > 0.02 && dot(p, p) < 900.0) b += rings(at) * rainfall * it.y * 0.5;
#endif
    vec3 bent = normalize(n + (side < 1.5 ? vec3(b.x, 0.0, b.y) : side < 3.5 ? vec3(0.0, b.y, b.x) : vec3(b.x, b.y, 0.0)));
    float seen = clamp(-dot(v, bent), 0.0, 1.0);
    float share = much * (0.13 + 0.87 * pow(1.0 - seen, 3.6));
    if (share < 0.012) return c;
    vec3 r = reflect(v, bent);
#if defined OVERWORLD
    vec3 sky = skyAt(day, r), mirror = cloudsFlat(day, world, r, sky, rainStrength);
    if (grainy) mirror = mix(sky, mirror, 0.4); // clouds only as a hint
    mirror *= it.y;
#elif defined NETHER
    vec3 mirror = linear(fogColor);
#else
    vec3 mirror = vec3(0.04, 0.025, 0.07);
#endif
#if WATER_REFLECTION > 0
    if (share > 0.11) {
        vec4 m = mirrored(p + n * 0.03, r, dither(gl_FragCoord.xy));
        mirror = mix(mirror, m.rgb, m.a);
    }
#endif
    return mix(c, mirror, share);
}
#endif

float random(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

vec3 stars(vec3 v, float amount) {
    vec3 a = abs(v);
    float side = max(a.x, max(a.y, a.z));
    vec3 cell = floor(v / side * 90.0);
    float r = random(cell);
    if (r < 0.985) return vec3(0.0);
    vec3 middle = normalize((cell + 0.25 + 0.5 * vec3(random(cell + 7.0), random(cell + 13.0), random(cell + 29.0))));
    // Round on the screen: a wide view would pull the ones at its edges into streaks
    vec3 ahead = -gbufferModelViewInverse[2].xyz, off = normalize(v) - middle;
    float c0 = clamp(dot(middle, ahead), 0.25, 1.0);
    vec3 outwards = middle * c0 - ahead;
    outwards /= max(length(outwards), 0.0001);
    float far1 = dot(off, outwards);
    float d = length(vec2(far1 / (c0 * c0), length(off - outwards * far1) / c0)) * 90.0;
    float twinkle = 0.75 + 0.25 * sin(frameTimeCounter * (1.0 + r * 3.0) + r * 5000.0);
    vec3 c = mix(vec3(0.75, 0.85, 1.25), vec3(1.2, 0.95, 0.75), random(cell + 3.0));
    return c * smoothstep(0.42, 0.0, d) * twinkle * amount * (0.4 + 1.6 * sq(random(cell + 5.0)));
}

vec3 heaven(Day day, vec3 v) {
    vec3 c = skyAt(day, v);
    float clear = (1.0 - rainStrength) * smoothstep(-0.03, 0.03, v.y);
    // The sun
    float s = dot(v, daySun);
    c += vec3(13.0, 10.5, 7.8) * smoothstep(0.99905, 0.99935, s) * smoothstep(-0.06, 0.02, daySun.y) * clear;
    // A rainbow, when the sun is back and the air still wet
    float bow = smoothstep(0.08, 0.6, wetness) * sq(1.0 - rainStrength) * smoothstep(0.03, 0.15, daySun.y);
    if (bow > 0.01) {
        float angle = degrees(acos(clamp(-dot(v, daySun), -1.0, 1.0)));
        vec3 band = clamp(1.0 - abs(angle - vec3(42.1, 41.3, 40.5)) * 1.15, 0.0, 1.0);
        c += band * band * vec3(0.95, 0.80, 1.05) * dayDirect.g * 0.050 * bow * smoothstep(-0.02, 0.12, v.y);
    }
    // The moon with its phase
    vec3 moon = -daySun;
    float m = dot(v, moon);
    if (m > 0.9985 && clear > 0.0) {
        vec3 side = normalize(cross(moon, vec3(0.0, 0.0, 1.0)));
        vec3 up = cross(side, moon);
        vec2 at = vec2(dot(v, side), dot(v, up)) / 0.040;
        float r2 = dot(at, at);
        if (r2 < 1.0) {
            vec3 n = vec3(at, sqrt(1.0 - r2));
            float phase = float(moonPhase) * 0.7854;
            float lit = smoothstep(-0.05, 0.18, dot(n, vec3(sin(phase), 0.0, cos(phase))));
            float spots = textureLod(noisetex, at * 0.09 + 0.3, 0.0).r;
            c += vec3(0.62, 0.68, 0.80) * (lit * (0.62 + 0.75 * spots) + 0.02) * smoothstep(1.0, 0.86, r2) * clear * smoothstep(0.1, -0.05, daySun.y);
        }
    }
    float night = smoothstep(0.02, -0.16, daySun.y);
    if (night > 0.0) c += stars(v, night * clear * 0.55);
    return c;
}

/* RENDERTARGETS: 0,4 */
void main() {
    Day day;
    day.sun = daySun;
    day.light = dayLight;
    day.direct = dayDirect;
    day.ambient = dayAmbient;
    day.zenith = dayZenith;
    day.horizon = dayHorizon;
    day.glow = dayGlow;
    float depth = texture2D(depthtex0, uv).x;
    vec3 p = place(uv, depth);
    vec3 c;
    float open = inDaylight();
    if (depth >= 1.0) {
        vec3 v = normalize(p);
#if defined OVERWORLD
        c = heaven(day, v);
#if CLOUDS > 0
        // Four looks between the pixels add up 4 x 4 of them, and with that the noise is gone (tiled)
        vec2 size = vec2(textureSize(colortex3, 0)), at = floor(uv * size + 0.5);
        vec4 cloud = 0.25 * (textureLod(colortex3, (at + vec2(1.0, 1.0)) / size, 0.0) + textureLod(colortex3, (at + vec2(-1.0, 1.0)) / size, 0.0)
            + textureLod(colortex3, (at + vec2(1.0, -1.0)) / size, 0.0) + textureLod(colortex3, (at - 1.0) / size, 0.0));
        c = c * cloud.a + cloud.rgb;
#endif
        if (isEyeInWater > 0) c = throughAir(c, day, v * far, open);
        else c *= max(1.0 - blindness, 0.0);
#elif defined NETHER
        c = linear(fogColor) * 1.5 + vec3(0.03, 0.006, 0.002);
#else
        float mist = textureLod(noisetex, v.xz / (abs(v.y) + 0.6) * 0.21 + frameTimeCounter * 0.0008, 0.0).r;
        float mist2 = textureLod(noisetex, v.xz / (abs(v.y) + 0.6) * 0.47 - frameTimeCounter * 0.0011, 0.0).r;
        c = vec3(0.010, 0.007, 0.020) + vec3(0.11, 0.045, 0.19) * sq(max(mist * 0.7 + mist2 * 0.6 - 0.42, 0.0)) * 3.0 + stars(v, 0.5);
#endif
    } else {
        c = texture2D(colortex0, uv).rgb;
#ifdef AO
        if (depth > 0.56) c *= texture2D(colortex5, uv).x;
#endif
#ifdef MIRRORS
        vec2 it = texture2D(colortex6, uv).xy;
        if (it.x > 0.0 && depth > 0.56) c = shining(c, it, p, day);
#endif
#if defined OVERWORLD && defined WATER_CAUSTICS
        if (isEyeInWater == 1) c *= mix(1.0, caustics((p + cameraPosition).xz - (p + cameraPosition).y * dayLight.xz), clamp(luma(dayDirect) * 0.22, 0.0, 0.7) * open);
#endif
        c = throughAir(c, day, p, open);
    }
    gl_FragData[0] = vec4(c, 1.0);
    gl_FragData[1] = vec4(c, 1.0);
}
#endif
