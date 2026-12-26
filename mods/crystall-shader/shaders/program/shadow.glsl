#include "/lib/common.glsl"
#include "/lib/shadow.glsl"
#ifdef VSH
#define pass out
#else
#define pass in
#endif
pass vec2 uv;
pass vec4 tint;

#ifdef VSH
uniform mat4 shadowModelViewInverse;
in vec4 mc_Entity;
in vec4 mc_midTexCoord;
#include "/lib/wind.glsl"

void main() {
    uv = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    tint = gl_Color;
    int kind = int(mc_Entity.x + 0.5);
    vec4 view = gl_ModelViewMatrix * gl_Vertex;
#if defined WAVING_PLANTS || defined WAVING_LEAVES
    if (kind >= 10002 && kind <= 10004) {
        vec3 at = (shadowModelViewInverse * view).xyz;
        float open = clamp(((gl_TextureMatrix[1] * gl_MultiTexCoord1).y - 0.03125) * 1.0667, 0.0, 1.0);
        at += wind(at + cameraPosition, kind, gl_MultiTexCoord0.y < mc_midTexCoord.y, open);
        view = shadowModelView * vec4(at, 1.0);
    }
#endif
    vec4 p = gl_ProjectionMatrix * view;
    p.xyz = bendShadow(p.xyz);
    // Water throws no shadow, its light is calculated where it is drawn
    gl_Position = kind == 10001 ? vec4(-10.0, -10.0, -10.0, 1.0) : p;
}
#endif

#ifdef FSH
uniform sampler2D tex;

/* RENDERTARGETS: 0 */
void main() {
    vec4 c = texture2D(tex, uv) * tint;
    if (c.a < 0.1) discard;
    gl_FragData[0] = c;
}
#endif
