// The shadow map: near the player it has more pixels than far away.
uniform mat4 shadowModelView, shadowProjection;

const float SHADOW_BEND = 0.86;

float shadowBend(vec2 p) { return length(p) * SHADOW_BEND + (1.0 - SHADOW_BEND); }

vec3 bendShadow(vec3 p) { return vec3(p.xy / shadowBend(p.xy), p.z * 0.25); }

// A place, and a direction, as the shadow map sees them. The light comes from far away: its projection only makes things
// smaller and moves them. Calculated for every pixel, because every number a corner hands over costs more on Apple's chips.
vec3 inShadowMap(vec3 p) {
    return mat3(shadowModelView) * p * vec3(shadowProjection[0].x, shadowProjection[1].y, shadowProjection[2].z)
        + shadowModelView[3].xyz * vec3(shadowProjection[0].x, shadowProjection[1].y, shadowProjection[2].z) + shadowProjection[3].xyz;
}
vec3 alongShadowMap(vec3 n) { return mat3(shadowModelView) * n * vec3(shadowProjection[0].x, shadowProjection[1].y, shadowProjection[2].z); }

#ifdef FSH
#ifdef SHADOWS
uniform sampler2DShadow shadowtex1;
#ifdef COLORED_SHADOWS
uniform sampler2DShadow shadowtex0;
uniform sampler2D shadowcolor0;
#endif

// p: a place seen from the camera, s: inShadowMap of it, side: alongShadowMap of its normal
vec3 shadowFrom(vec3 p, vec3 s, vec3 side, float noise) {
    float away = max(abs(p.x), abs(p.z)) / shadowDistance;
    if (away > 1.0) return vec3(1.0);
    float bend = shadowBend(s.xy);
    // Against stripes: a little away from the surface, more where the map is coarse
    vec3 at = bendShadow(s + side * (0.040 + 0.46 * bend * 1024.0 / float(shadowMapResolution))) * 0.5 + 0.5;
    if (at.x <= 0.0 || at.y <= 0.0 || at.x >= 1.0 || at.y >= 1.0) return vec3(1.0);
    at.z -= 0.00018;
    float lit;
#if SHADOW_SOFT == 0
    lit = shadow2D(shadowtex1, at).x;
#else
    float r = (SHADOW_SOFT == 1 ? 1.1 : 1.9) / float(shadowMapResolution);
    float turn = noise * 6.2832;
    vec2 a = vec2(cos(turn), sin(turn)) * r, b = vec2(-a.y, a.x);
#if SHADOW_SOFT == 1
    lit = (shadow2D(shadowtex1, at + vec3(a, 0.0)).x + shadow2D(shadowtex1, at - vec3(a, 0.0)).x) * 0.5;
#else
    lit = (shadow2D(shadowtex1, at + vec3(a, 0.0)).x + shadow2D(shadowtex1, at - vec3(a, 0.0)).x
        + shadow2D(shadowtex1, at + vec3(b * 0.55, 0.0)).x + shadow2D(shadowtex1, at - vec3(b * 0.55, 0.0)).x) * 0.25;
#endif
#endif
    vec3 c = vec3(lit);
#ifdef COLORED_SHADOWS
    if (lit > 0.01) {
        // Crystall draws the glass into a coarser map: a little more distance, or it would color itself
        float glass = 1.0 - shadow2D(shadowtex0, at - vec3(0.0, 0.0, 0.0004)).x;
        if (glass > 0.01) {
            vec4 t = texture2D(shadowcolor0, at.xy);
            c *= mix(vec3(1.0), linear(t.rgb) * 1.5 * (1.0 - t.a * 0.4), glass);
        }
    }
#endif
    return mix(c, vec3(1.0), smoothstep(0.82, 1.0, away));
}
#else
vec3 shadowFrom(vec3 p, vec3 s, vec3 side, float noise) { return vec3(1.0); }
#endif
vec3 shadowAt(vec3 p, vec3 n, float noise) { return shadowFrom(p, inShadowMap(p), alongShadowMap(n), noise); }
#endif
