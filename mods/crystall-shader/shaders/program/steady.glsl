// composite: every frame looks half a pixel further, and together they have smooth edges (TAA)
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
uniform sampler2D colortex0, colortex1, depthtex0;
uniform mat4 gbufferPreviousModelView, gbufferPreviousProjection;
uniform vec3 previousCameraPosition;

// Bright pixels count less, or they would flicker
vec3 calm(vec3 c) { return c / (1.0 + luma(c)); }
vec3 wild(vec3 c) { return c / max(1.0 - luma(c), 0.02); }

/* RENDERTARGETS: 1 */
void main() {
    vec2 px = 1.0 / screen;
    vec3 now = calm(texture2D(colortex0, uv).rgb);
    // The nearest of the neighbours says how the edge moves
    float depth = texture2D(depthtex0, uv).x;
    vec2 at = uv;
    for (int i = 0; i < 4; i++) {
        vec2 o = uv + px * (i == 0 ? vec2(1.0, 1.0) : i == 1 ? vec2(-1.0, 1.0) : i == 2 ? vec2(1.0, -1.0) : vec2(-1.0, -1.0));
        float d = textureLod(depthtex0, o, 0.0).x;
        if (d < depth) {
            depth = d;
            at = o;
        }
    }
    vec2 before = uv;
    if (depth > 0.56) {
        vec3 p = place(at, depth);
        if (depth < 1.0) p += cameraPosition - previousCameraPosition;
        vec4 q = gbufferPreviousProjection * (gbufferPreviousModelView * vec4(p, depth < 1.0 ? 1.0 : 0.0));
        before = q.xy / q.w * 0.5 + 0.5 + (uv - at);
    }
    if (before.x < 0.0 || before.y < 0.0 || before.x > 1.0 || before.y > 1.0) {
        gl_FragData[0] = vec4(wild(now), 1.0);
        return;
    }
    // What was there has to fit to what is around now
    vec3 a = calm(textureLod(colortex0, uv + vec2(px.x, 0.0), 0.0).rgb), b = calm(textureLod(colortex0, uv - vec2(px.x, 0.0), 0.0).rgb);
    vec3 c = calm(textureLod(colortex0, uv + vec2(0.0, px.y), 0.0).rgb), d = calm(textureLod(colortex0, uv - vec2(0.0, px.y), 0.0).rgb);
    vec3 middle = (now + a + b + c + d) * 0.2;
    vec3 spread = sqrt(max((now * now + a * a + b * b + c * c + d * d) * 0.2 - middle * middle, 0.0)) * 1.35 + 0.002;
    // Sharper than a plain look: five reads instead of sixteen for a Catmull-Rom curve
    vec2 pos = before * screen, mid = floor(pos - 0.5) + 0.5, f = pos - mid;
    vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f)), w1 = 1.0 + f * f * (-2.5 + 1.5 * f), w2 = f * (0.5 + f * (2.0 - 1.5 * f)), w3 = f * f * (-0.5 + 0.5 * f);
    vec2 w12 = w1 + w2, t0 = (mid - 1.0) * px, t3 = (mid + 2.0) * px, t12 = (mid + w2 / w12) * px;
    vec4 sum = vec4(textureLod(colortex1, vec2(t12.x, t0.y), 0.0).rgb, 1.0) * w12.x * w0.y
        + vec4(textureLod(colortex1, vec2(t0.x, t12.y), 0.0).rgb, 1.0) * w0.x * w12.y
        + vec4(textureLod(colortex1, t12, 0.0).rgb, 1.0) * w12.x * w12.y
        + vec4(textureLod(colortex1, vec2(t3.x, t12.y), 0.0).rgb, 1.0) * w3.x * w12.y
        + vec4(textureLod(colortex1, vec2(t12.x, t3.y), 0.0).rgb, 1.0) * w12.x * w3.y;
    vec3 old = calm(max(sum.rgb / sum.a, 0.0));
    old = clamp(old, middle - spread, middle + spread);
    float moved = length((before - uv) * screen);
    gl_FragData[0] = vec4(wild(mix(old, now, clamp(0.075 + moved * 0.006, 0.0, 0.2))), 1.0);
}
#endif
