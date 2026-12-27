// Things that are not lit: lines, beams, eyes in the dark, the shimmer of enchanted things, cracks in blocks
#include "/lib/common.glsl"
#ifdef VSH
#define pass out
#else
#define pass in
#endif
pass vec2 uv;
pass vec4 tint;

#ifdef VSH
void main() {
    uv = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    tint = gl_Color;
#ifdef GLINT
    // The same position as the armour under it
    vec4 view = gl_ModelViewMatrix * gl_Vertex;
#ifdef HAND
    gl_Position = gl_ProjectionMatrix * view;
#else
    gl_Position = project(view);
#endif
#else
    gl_Position = project(gl_ModelViewMatrix * gl_Vertex);
#endif
}
#endif

#ifdef FSH
uniform sampler2D tex;

/* RENDERTARGETS: 0 */
void main() {
#ifdef UNTEXTURED
    vec4 c = tint;
#else
    vec4 c = texture2D(tex, uv) * tint;
    if (c.a < 0.01) discard;
#endif
#ifdef CRACKS
    gl_FragData[0] = c;
#else
    gl_FragData[0] = vec4(linear(c.rgb) * STRENGTH, c.a);
#endif
}
#endif
