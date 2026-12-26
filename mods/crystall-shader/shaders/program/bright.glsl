// composite1, a quarter of the size: what glows, and the rays of light in the air (alpha)
#include "/lib/common.glsl"
#include "/lib/light.glsl"
#include "/lib/shadow.glsl"

#ifdef VSH
out vec2 uv;
void main() {
    gl_Position = ftransform();
    uv = gl_MultiTexCoord0.xy;
}
#endif

#ifdef FSH
in vec2 uv;
uniform sampler2D colortex0, colortex1, depthtex0;
#ifdef TAA
#define SCENE colortex1
#else
#define SCENE colortex0
#endif

/* RENDERTARGETS: 2 */
void main() {
    vec2 px = 1.0 / screen;
    vec3 c = vec3(0.0);
#ifdef BLOOM
    c = textureLod(SCENE, uv + px * vec2(1.0, 1.0), 0.0).rgb + textureLod(SCENE, uv + px * vec2(-1.0, 1.0), 0.0).rgb
        + textureLod(SCENE, uv + px * vec2(1.0, -1.0), 0.0).rgb + textureLod(SCENE, uv + px * vec2(-1.0, -1.0), 0.0).rgb;
    c = min(c * 0.25, vec3(12.0));
#endif
    float rays = 0.0;
#if defined GODRAYS && defined SHADOWS && defined OVERWORLD
    vec3 p = place(uv, textureLod(depthtex0, uv, 0.0).x);
    float away = length(p);
    vec3 v = p / away;
    float reach = min(away, min(shadowDistance, 72.0));
    const int STEPS = 7;
    float noise = dither(gl_FragCoord.xy);
    // The way of the ray through the shadow map is a straight line
    vec4 a = shadowProjection * (shadowModelView * vec4(0.0, 0.0, 0.0, 1.0));
    vec4 b = shadowProjection * (shadowModelView * vec4(v * reach, 1.0));
    for (int i = 0; i < STEPS; i++) {
        float t = (float(i) + noise) / float(STEPS);
        vec3 at = bendShadow(mix(a.xyz, b.xyz, t * t)) * 0.5 + 0.5;
        rays += shadow2D(shadowtex1, at).x * t * 2.0;
    }
    rays = rays / float(STEPS) * reach / 72.0;
#endif
    gl_FragData[0] = vec4(c, rays);
}
#endif
