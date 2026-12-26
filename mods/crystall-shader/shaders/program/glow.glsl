// composite2, a quarter of the size: puts the glow together. In full size it would be the most expensive part of the picture.
#include "/lib/common.glsl"

#ifdef VSH
out vec2 uv;
void main() {
    gl_Position = ftransform();
    uv = gl_MultiTexCoord0.xy;
}
#endif

#ifdef FSH
in vec2 uv;
uniform sampler2D colortex2;
const bool colortex2MipmapEnabled = true;

// Smooth also where the picture is very small
vec4 soft(float lod) {
    vec2 o = exp2(lod) * 4.0 / screen * 0.5;
    return (textureLod(colortex2, uv + o, lod) + textureLod(colortex2, uv - o, lod)
        + textureLod(colortex2, uv + vec2(o.x, -o.y), lod) + textureLod(colortex2, uv + vec2(-o.x, o.y), lod)) * 0.25;
}

/* RENDERTARGETS: 7 */
void main() {
    vec4 near = soft(1.0);
    gl_FragData[0] = vec4(near.rgb * 0.42 + soft(3.0).rgb * 0.34 + soft(5.0).rgb * 0.24, near.a);
}
#endif
