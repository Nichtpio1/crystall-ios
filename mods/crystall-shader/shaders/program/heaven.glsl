// deferred: clouds and darker corners, in half the size
#include "/lib/common.glsl"
#include "/lib/light.glsl"

#ifdef VSH
out vec2 uv;
void main() {
    gl_Position = ftransform();
    uv = gl_MultiTexCoord0.xy;
}
#endif

#ifdef FSH
in vec2 uv;
uniform sampler2D noisetex, depthtex0;
#include "/lib/clouds.glsl"

#ifdef AO
// The middle of the pixel of the whole picture. In half the size every look falls between two pixels: which one it takes
// would change from row to row, and flat ground got dark lines
vec2 onPixel(vec2 at) { return (floor(at * screen - 0.25) + 0.5) / screen; }

// How much of the half ball over a place is covered by what is near
float corners(vec3 p, vec3 n, float noise) {
    float r = clamp(0.62 / -(mat3(gbufferModelView) * p).z, 0.004, 0.12);
    vec2 size = vec2(r * gbufferProjection[0].x, r * gbufferProjection[1].y) * 0.5;
    float sum = 0.0;
    for (int i = 0; i < 5; i++) {
        float turn = (noise + float(i) * 0.4) * 6.2832;
        float wide = (float(i) + 0.35 + noise * 0.6) / 5.6;
        vec2 at = onPixel(uv + vec2(cos(turn), sin(turn)) * size * wide);
        vec3 d = place(at, textureLod(depthtex0, at, 0.0).x) - p;
        float l = dot(d, d);
        sum += max(dot(n, d) / sqrt(l + 0.0004) - 0.12, 0.0) * clamp(1.4 - l * 1.1, 0.0, 1.0);
    }
    return clamp(1.0 - sum * 0.36, 0.0, 1.0);
}
#endif

/* RENDERTARGETS: 3,5 */
void main() {
    vec2 px = 1.0 / screen;
    float depth = textureLod(depthtex0, uv, 0.0).x;
    float noise = dither(gl_FragCoord.xy);
    vec4 cloud = vec4(0.0, 0.0, 0.0, 1.0);
    float corner = 1.0;
#if defined OVERWORLD && CLOUDS > 0
    float most = max(max(textureLod(depthtex0, uv + px * vec2(2.0, 2.0), 0.0).x, textureLod(depthtex0, uv + px * vec2(-2.0, 2.0), 0.0).x),
        max(textureLod(depthtex0, uv + px * vec2(2.0, -2.0), 0.0).x, textureLod(depthtex0, uv + px * vec2(-2.0, -2.0), 0.0).x));
    // The sky next to it looks at this one, too (world.glsl)
    if (most < 1.0) most = max(max(textureLod(depthtex0, uv + px * vec2(4.0, 4.0), 0.0).x, textureLod(depthtex0, uv + px * vec2(-4.0, 4.0), 0.0).x),
        max(textureLod(depthtex0, uv + px * vec2(4.0, -4.0), 0.0).x, textureLod(depthtex0, uv + px * vec2(-4.0, -4.0), 0.0).x));
    if (max(most, depth) >= 1.0 && isEyeInWater < 2) {
        vec3 v = normalize(place(uv, 1.0));
        Day day = dayFor(normalize(toWorld(sunPosition)), normalize(toWorld(shadowLightPosition)), rainStrength);
        cloud = clouds(day, cameraPosition, v, tiled(gl_FragCoord.xy), rainStrength, CLOUD_STEPS);
    }
#endif
#ifdef AO
    vec2 at = onPixel(uv);
    depth = textureLod(depthtex0, at, 0.0).x;
    if (depth < 1.0 && depth > 0.56) {
        vec3 p = place(at, depth);
        if (dot(p, p) < 2500.0) {
            // The normal out of the neighbours, from the side that belongs to the same thing
            vec3 r = place(at + vec2(px.x * 2.0, 0.0), textureLod(depthtex0, at + vec2(px.x * 2.0, 0.0), 0.0).x) - p;
            vec3 l = p - place(at - vec2(px.x * 2.0, 0.0), textureLod(depthtex0, at - vec2(px.x * 2.0, 0.0), 0.0).x);
            vec3 u = place(at + vec2(0.0, px.y * 2.0), textureLod(depthtex0, at + vec2(0.0, px.y * 2.0), 0.0).x) - p;
            vec3 b = p - place(at - vec2(0.0, px.y * 2.0), textureLod(depthtex0, at - vec2(0.0, px.y * 2.0), 0.0).x);
            vec3 n = normalize(cross(dot(r, r) < dot(l, l) ? r : l, dot(u, u) < dot(b, b) ? u : b));
            corner = mix(corners(p, n, noise), 1.0, smoothstep(400.0, 2500.0, dot(p, p)));
        }
    }
#endif
    gl_FragData[0] = cloud;
    gl_FragData[1] = vec4(corner);
}
#endif
