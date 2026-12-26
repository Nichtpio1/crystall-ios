// Minecraft 1.17 and newer make a thin band out of a line: its normal says where the line goes
#include "/lib/common.glsl"
#ifdef VSH
#define pass out
#else
#define pass in
#endif
pass vec4 tint;

#ifdef VSH
void main() {
    tint = gl_Color;
    vec4 a = gl_ProjectionMatrix * (gl_ModelViewMatrix * vec4(gl_Vertex.xyz, 1.0));
    vec4 b = gl_ProjectionMatrix * (gl_ModelViewMatrix * vec4(gl_Vertex.xyz + gl_Normal, 1.0));
    a.xyz *= 1.0 - 1.0 / 256.0;
    b.xyz *= 1.0 - 1.0 / 256.0;
    vec2 along = normalize((b.xy / b.w - a.xy / a.w) * screen);
    vec2 side = vec2(-along.y, along.x) * max(2.5, viewWidth / 1920.0 * 2.5) / screen;
    if (side.x < 0.0) side = -side;
    a.xy += (gl_VertexID % 2 == 0 ? side : -side) * a.w;
    a.xy += jitter() * a.w;
    gl_Position = a;
}
#endif

#ifdef FSH
/* RENDERTARGETS: 0 */
void main() { gl_FragData[0] = vec4(linear(tint.rgb), tint.a); }
#endif
