// Everything that is lit: blocks, animals, things in the hand, particles, rain.
// TERRAIN: with waving plants and glowing blocks. LATE: drawn after the sky, so it adds the distance itself.
#include "/lib/common.glsl"
#include "/lib/light.glsl"
#include "/lib/shadow.glsl"
#ifdef LATE
#include "/lib/air.glsl"
#endif

#ifdef VSH
#define pass out
#else
#define pass in
#endif
pass vec2 uv;
pass vec2 lamp;     // x: torches, y: sky
pass vec4 tint;
pass vec3 normal;
pass vec3 spot;     // seen from the camera
pass vec3 direct;   // light of sun or moon on this side
pass vec3 around;   // light of the sky on this side
flat pass float glows; // under 0: plants
#if !defined LATE && (defined SHINY_BLOCKS || defined RAIN_PUDDLES)
#define SHINES
flat pass float shiny;
flat pass float snowy;
#endif
#ifdef OVERWORLD
pass vec3 mapSpot;  // the same in the shadow map
pass vec3 mapSide;
#endif
#ifdef LATE
flat pass vec3 daySun, dayLight, dayDirect, dayAmbient, dayZenith, dayHorizon, dayGlow;
#endif

#ifdef VSH
#ifdef TERRAIN
in vec4 mc_Entity;
in vec4 mc_midTexCoord;
#include "/lib/wind.glsl"
#endif

void main() {
    uv = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lamp = clamp(((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy - 0.03125) * 1.0667, 0.0, 1.0);
    tint = gl_Color;
    vec4 view = gl_ModelViewMatrix * gl_Vertex;
    normal = toWorld(normalize(gl_NormalMatrix * gl_Normal));
    spot = (gbufferModelViewInverse * view).xyz;
    glows = 0.0;
    float leafy = 0.0;
#ifdef SHINES
    shiny = 0.0;
    snowy = 0.0;
#if defined TERRAIN && defined SHINY_BLOCKS
    int smoothness = int(mc_Entity.x + 0.5) - 10010;
    shiny = smoothness == 1 ? 0.95 : smoothness == 3 ? 0.42 : smoothness == 4 ? 0.60 : smoothness == 5 ? 0.51 : 0.0;
    snowy = smoothness == 5 ? 1.0 : 0.0;
#endif
#endif
#ifdef TERRAIN
    int kind = int(mc_Entity.x + 0.5);
    glows = kind == 10005 ? 1.0 : kind == 10006 ? 2.0 : kind == 10007 ? 0.45 : 0.0;
    leafy = kind == 10002 || kind == 10003 ? 1.0 : kind == 10004 ? 0.75 : 0.0;
    if (leafy > 0.0) glows = -1.0;
    vec3 blown = wind(spot + cameraPosition, kind, gl_MultiTexCoord0.y < mc_midTexCoord.y, lamp.y);
    if (blown != vec3(0.0)) {
        spot += blown;
        view = gbufferModelView * vec4(spot, 1.0);
    }
#endif
#ifdef HAND
    gl_Position = gl_ProjectionMatrix * view;
#else
    gl_Position = project(view);
#endif

    Day day = dayFor(normalize(toWorld(sunPosition)), normalize(toWorld(shadowLightPosition)), rainStrength);
#if defined OVERWORLD
    float side = dot(normal, day.light);
    // Leaves and grass let light through
    side = leafy > 0.0 ? mix(max(side, 0.0), 0.62, 0.8) : max(side, 0.0);
#ifdef PARTICLES
    side = 0.6;
#endif
    direct = day.direct * side * smoothstep(0.0, 0.35, lamp.y);
    // Leaves against the sun are bright
    if (leafy > 0.0) direct *= 1.0 + 0.9 * sq(sq(max(dot(normalize(spot), day.light), 0.0)));
    float up = leafy == 1.0 ? 1.0 : normal.y * 0.5 + 0.5;
    around = mix(day.horizon * 0.34 + day.ambient * 0.20, day.ambient, up) * lamp.y * lamp.y * (0.25 + 0.75 * lamp.y);
    // What the ground throws back
    around += day.direct * 0.055 * (1.0 - up) * lamp.y * lamp.y;
#elif defined NETHER
    direct = vec3(0.0);
    around = (linear(fogColor) * 0.9 + vec3(0.17, 0.085, 0.055)) * (0.72 + 0.28 * normal.y);
#else
    direct = vec3(0.0);
    around = vec3(0.19, 0.155, 0.27) * (0.70 + 0.30 * normal.y) + vec3(0.20, 0.15, 0.27) * max(dot(normal, normalize(vec3(0.35, 0.75, -0.5))), 0.0);
#endif
    around += vec3(0.0038, 0.0044, 0.0058) * (1.0 + screenBrightness * 3.5);
    around += nightVision * vec3(0.30, 0.34, 0.38);
#if defined OVERWORLD
    mapSpot = inShadowMap(spot);
    mapSide = alongShadowMap(leafy > 0.0 ? vec3(0.0, 0.4, 0.0) : normal);
#endif
#ifdef LATE
    daySun = day.sun;
    dayLight = day.light;
    dayDirect = day.direct;
    dayAmbient = day.ambient;
    dayZenith = day.zenith;
    dayHorizon = day.horizon;
    dayGlow = day.glow;
#endif
}
#endif

#ifdef FSH
uniform sampler2D tex;
uniform vec4 entityColor;
uniform int heldBlockLightValue, heldBlockLightValue2;
#if defined SHINES && defined TERRAIN && defined OVERWORLD && defined RAIN_PUDDLES
#define PUDDLES
uniform sampler2D noisetex;
#endif

/* RENDERTARGETS: 0 */
#ifdef SHINES
/* RENDERTARGETS: 0,6 */
#endif
void main() {
    vec4 c = texture2D(tex, uv) * tint;
#ifdef RAIN
    // Some mods and resource packs fill the whole picture of the rain: layer over layer that is a wall of fog. Then the
    // drops are drawn here: thin streaks, each column with its own length and place
    float filled = min(min(texture2D(tex, vec2(0.11, 0.07)).a, texture2D(tex, vec2(0.37, 0.29)).a), min(texture2D(tex, vec2(0.62, 0.58)).a, texture2D(tex, vec2(0.86, 0.83)).a));
    if (filled > 0.3) {
        float column = floor(uv.x * 16.0), chance = fract(sin(column * 12.9898 + 4.1) * 43758.5453);
        float along = fract(uv.y * 1.5 + chance * 7.0), across = abs(fract(uv.x * 16.0) - 0.5);
        c = vec4(0.60, 0.68, 0.82, 0.8 * step(0.74, chance) * step(across, 0.16) * smoothstep(0.0, 0.08, along) * smoothstep(0.26, 0.18, along)) * vec4(1.0, 1.0, 1.0, tint.a);
    }
#endif
#ifdef ENTITY
    c.rgb = mix(c.rgb, entityColor.rgb, entityColor.a);
#endif
#ifndef SOLID
    if (c.a < 0.1) discard;
#endif
    vec3 paint = linear(c.rgb);
#ifdef RAIN
    // Drops have no colour of their own. Snow is brighter and stays
    paint = max(paint, vec3(0.52, 0.56, 0.61));
#elif defined PARTICLES
    // The same for drops that splash
    if (c.r < c.b * 0.36 && c.g < c.b * 0.52 && lamp.x < 0.9) {
        paint = vec3(0.46, 0.56, 0.64);
        c.a *= 0.6;
    }
#elif defined TERRAIN && defined SHINES
    // Old ice is a very strong blue
    if (shiny > 0.9) paint = mix(paint, vec3(luma(paint)), 0.38) * 1.12;
#endif

#ifdef SHINES
    float shine = shiny;
#ifdef PUDDLES
    if (puddles > 0.01 && lamp.y > 0.75 && glows == 0.0) {
        float wet = puddles * smoothstep(0.75, 0.95, lamp.y);
        if (normal.y > 0.9) {
            vec2 at = (spot + cameraPosition).xz;
            float pool = smoothstep(0.50, 0.64, textureLod(noisetex, at * 0.0131, 0.0).r * 0.62 + textureLod(noisetex, at * 0.0533 + 0.3, 0.0).r * 0.38) * wet;
            paint *= 1.0 - 0.28 * wet - 0.22 * pool;
            shine = max(shine, 0.10 * wet + 0.80 * pool);
        } else {
            paint *= 1.0 - 0.18 * wet;
        }
    }
#endif
#endif
    vec3 light = around;
    vec3 sunlit = vec3(0.0);
#if defined OVERWORLD
    if (direct.r + direct.b > 0.0005) {
        sunlit = direct * shadowFrom(spot, mapSpot, mapSide, dither(gl_FragCoord.xy));
        light += sunlit;
    }
#endif

    float torch = lamp.x;
    float held = float(max(heldBlockLightValue, heldBlockLightValue2));
    if (held > 0.0) torch = max(torch, (held - length(spot) * 1.15) * 0.0625);
    float t2 = torch * torch;
    // Next to the sun a torch is hard to see
    vec3 fire = vec3(1.0, 0.56, 0.27) * (t2 * torch * 1.05 + t2 * t2 * t2 * t2 * 1.5);
    light += fire;

    vec3 lit = paint * light;
#if defined SHINES && defined TERRAIN && defined OVERWORLD
    // The sheen on snow: broad, and only where the sun gets to
    if (snowy > 0.5) lit += sunlit * 0.55 * pow(max(dot(reflect(normalize(spot), normal), toWorld(normalize(shadowLightPosition))), 0.0), 18.0);
#endif
#ifdef TERRAIN
    if (glows > 0.0) {
        float bright = luma(paint);
        lit = glows == 2.0 ? paint * 3.4 : mix(lit, paint * (1.2 + 3.6 * glows), smoothstep(0.12, 0.55, bright) * min(glows * 1.4, 1.0));
    }
#endif
#ifdef LATE
    Day day;
    day.sun = daySun;
    day.light = dayLight;
    day.direct = dayDirect;
    day.ambient = dayAmbient;
    day.zenith = dayZenith;
    day.horizon = dayHorizon;
    day.glow = dayGlow;
    lit = throughAir(lit, day, spot, inDaylight());
#ifdef RAIN
    c.a *= 0.34;
#endif
#endif
    gl_FragData[0] = vec4(lit, c.a);
#ifdef SHINES
    float facing = abs(normal.y) > 0.7 ? (normal.y > 0.0 ? 0.0 : 1.0) : abs(normal.x) > 0.7 ? (normal.x > 0.0 ? 2.0 : 3.0) : normal.z > 0.0 ? 4.0 : 5.0;
    gl_FragData[1] = vec4(shine > 0.02 ? (1.0 + facing + 6.0 * floor(shine * 41.0 + 0.5)) / 255.0 : 0.0, lamp.y * lamp.y, 0.0, 1.0);
#endif
}
#endif
