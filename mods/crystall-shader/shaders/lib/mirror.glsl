// Mirrors: follows a ray over the finished picture. Needs DEPTHS (its depth) and SCENERY (its colours).

// Distance along the view of a depth
float deep(float depth) { return gbufferProjection[3].z / (depth * 2.0 - 1.0 + gbufferProjection[2].z); }

#if WATER_REFLECTION > 0
// a: how sure the hit is
vec4 mirrored(vec3 from, vec3 v, float noise) {
    const int STEPS = WATER_REFLECTION == 1 ? 9 : 16;
    const float STRIDE = WATER_REFLECTION == 1 ? 1.62 : 1.33;
    // On the screen the ray is a straight line, too: place and direction are turned once, not at every step
    mat3 view = mat3(gbufferModelView);
    vec4 a = gbufferProjection * vec4(view * (from - gbufferModelViewInverse[3].xyz), 1.0);
    vec4 b = gbufferProjection * vec4(view * v, 0.0);
    a.xy = (a.xy + (1.0 + jitter()) * a.w) * 0.5;
    b.xy = (b.xy + (1.0 + jitter()) * b.w) * 0.5;
    float t = 0.0, hop = 0.35 + length(from) * 0.025, last = 0.0;
    for (int i = 0; i < STEPS; i++) {
        last = t;
        t += hop * (0.65 + 0.7 * noise);
        hop *= STRIDE;
        vec3 s = a.xyw + b.xyw * t;
        if (s.z < 0.05) break;
        s.xy /= s.z;
        if (s.x < 0.0 || s.x > 1.0 || s.y < 0.0 || s.y > 1.0) break;
        float depth = textureLod(DEPTHS, s.xy, 0.0).x;
        float behind = s.z - deep(depth);
        if (behind > 0.0 && depth < 1.0) {
            if (behind > (t - last) * 1.3 + 0.25) continue;
            // Closer in on the place
            for (int k = 0; k < 4; k++) {
                float middle = (last + t) * 0.5;
                vec3 m = a.xyw + b.xyw * middle;
                m.xy /= m.z;
                if (m.z > deep(textureLod(DEPTHS, m.xy, 0.0).x)) { t = middle; s = m; } else last = middle;
            }
            vec2 edge = min(s.xy, 1.0 - s.xy);
            return vec4(textureLod(SCENERY, s.xy, 0.0).rgb, smoothstep(0.0, 0.10, min(edge.x * 1.3, edge.y)));
        }
    }
    return vec4(0.0);
}
#endif
