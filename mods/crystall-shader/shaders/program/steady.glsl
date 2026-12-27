// composite: every frame looks half a pixel further, and together they have smooth edges (TAA).
// In Crystall the world can be smaller than the picture: then they also make the full size.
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
    float larger = finished.x / viewWidth;
    bool enlarge = larger > 1.001;
    // Where this place lies in the small picture of now, and the pixel next to it
    vec2 lies = (uv + jitter() * 0.5) * screen, pixel = floor(lies) + 0.5, off = pixel - lies;
    vec2 here = enlarge ? pixel * px : uv;
    vec3 now = calm(textureLod(colortex0, here, 0.0).rgb);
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
        // place() takes the half pixel out, the old picture has none
        before = q.xy / q.w * 0.5 + 0.5 + (uv - at) + jitter() * 0.5;
    }
    if (before.x < 0.0 || before.y < 0.0 || before.x > 1.0 || before.y > 1.0) {
        gl_FragData[0] = vec4(wild(now), 1.0);
        return;
    }
    // What was there has to fit to what is around now
    vec3 a = calm(textureLod(colortex0, here + vec2(px.x, 0.0), 0.0).rgb), b = calm(textureLod(colortex0, here - vec2(px.x, 0.0), 0.0).rgb);
    vec3 c = calm(textureLod(colortex0, here + vec2(0.0, px.y), 0.0).rgb), d = calm(textureLod(colortex0, here - vec2(0.0, px.y), 0.0).rgb);
    float moved = length((before - uv) * finished);
    // Small pixels hide what is fine: a calm picture may keep it
    float wide = enlarge ? mix(1.9, 1.3, min(moved, 1.0)) : 1.35;
    vec3 middle = (now + a + b + c + d) * 0.2;
    vec3 spread = sqrt(max((now * now + a * a + b * b + c * c + d * d) * 0.2 - middle * middle, 0.0)) * wide + 0.002;
    // Sharper than a plain look: five reads instead of sixteen for a Catmull-Rom curve
    vec2 most = 1.0 / finished;
    vec2 pos = before * finished, mid = floor(pos - 0.5) + 0.5, f = pos - mid;
    vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f)), w1 = 1.0 + f * f * (-2.5 + 1.5 * f), w2 = f * (0.5 + f * (2.0 - 1.5 * f)), w3 = f * f * (-0.5 + 0.5 * f);
    vec2 w12 = w1 + w2, t0 = (mid - 1.0) * most, t3 = (mid + 2.0) * most, t12 = (mid + w2 / w12) * most;
    vec4 sum = vec4(textureLod(colortex1, vec2(t12.x, t0.y), 0.0).rgb, 1.0) * w12.x * w0.y
        + vec4(textureLod(colortex1, vec2(t0.x, t12.y), 0.0).rgb, 1.0) * w0.x * w12.y
        + vec4(textureLod(colortex1, t12, 0.0).rgb, 1.0) * w12.x * w12.y
        + vec4(textureLod(colortex1, vec2(t3.x, t12.y), 0.0).rgb, 1.0) * w3.x * w12.y
        + vec4(textureLod(colortex1, vec2(t12.x, t3.y), 0.0).rgb, 1.0) * w12.x * w3.y;
    vec3 old = calm(max(sum.rgb / sum.a, 0.0));
    old = clamp(old, middle - spread, middle + spread);
    float share = clamp(0.075 + moved * 0.006, 0.0, 0.2);
    if (enlarge) {
        // The nearer a small pixel is to this place, the more it says about it
        float k = -2.0 * larger * larger;
        float w = exp(k * dot(off, off));
        vec4 side = exp(k * vec4(dot(off + vec2(1.0, 0.0), off + vec2(1.0, 0.0)), dot(off - vec2(1.0, 0.0), off - vec2(1.0, 0.0)),
            dot(off + vec2(0.0, 1.0), off + vec2(0.0, 1.0)), dot(off - vec2(0.0, 1.0), off - vec2(0.0, 1.0))));
        now = (now * w + a * side.x + b * side.y + c * side.z + d * side.w) / (w + side.x + side.y + side.z + side.w);
        share *= 0.15 + 1.6 * w;
    }
    gl_FragData[0] = vec4(wild(mix(old, now, share)), 1.0);
}
#endif
