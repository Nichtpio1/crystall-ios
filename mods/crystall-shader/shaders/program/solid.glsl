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
flat pass float glows;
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
#ifdef TERRAIN
    int kind = int(mc_Entity.x + 0.5);
    glows = kind == 10005 ? 1.0 : kind == 10006 ? 2.0 : kind == 10007 ? 0.45 : 0.0;
    leafy = kind == 10002 || kind == 10003 ? 1.0 : kind == 10004 ? 0.75 : 0.0;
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

/* RENDERTARGETS: 0 */
void main() {
    vec4 c = texture2D(tex, uv) * tint;
#ifdef ENTITY
    c.rgb = mix(c.rgb, entityColor.rgb, entityColor.a);
#endif
#ifndef SOLID
    if (c.a < 0.1) discard;
#endif
    vec3 paint = linear(c.rgb);

    vec3 light = around;
#if defined OVERWORLD
    if (direct.r + direct.b > 0.0005) {
        light += direct * shadowFrom(spot, mapSpot, mapSide, dither(gl_FragCoord.xy));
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
    c.a *= 0.45;
#endif
#endif
    gl_FragData[0] = vec4(lit, c.a);
}
#endif
