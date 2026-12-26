// Water on the view: after diving it runs down and dries, and a few drops fall into the face when one looks up in the rain.
// Every drop is a small lens that shows the world upside down.

// Three numbers out of two, after Dave Hoskins' "Hash without Sine" (MIT)
vec3 chances(vec2 p) {
    vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yxz + 33.33);
    return fract((q.xxy + q.yzz) * q.zyx);
}

// d: seen from its middle, in its own size. xy: how far it bends the view, z: is there a drop, w: how bright
vec4 dropAt(vec2 d, float size) {
    float l = dot(d, d);
    if (l >= 1.0) return vec4(0.0, 0.0, 0.0, 1.0);
    float there = smoothstep(1.0, 0.72, l);
    vec2 g = d - vec2(-0.34, 0.40);
    float light = 1.0 - 0.42 * smoothstep(0.35, 1.0, l) * (0.65 - 0.35 * d.y) + 0.9 * smoothstep(0.075, 0.0, dot(g, g));
    return vec4(-d * size * (1.6 + 2.2 * l) * there, there, mix(1.0, light, there));
}

// p: the place on the screen, its height is 1. much: 1 just out of the water, 0 dry
vec4 dropsAt(vec2 p, float much) {
    vec4 best = vec4(0.0, 0.0, 0.0, 1.0);
    // Drops that sit there. Each one dries at its own time
    for (int i = 0; i < 3; i++) {
        float size = i == 0 ? 0.190 : i == 1 ? 0.105 : 0.052;
        vec2 g = p / size + float(i) * 17.31;
        vec3 h = chances(floor(g) + float(i) * 31.0);
        float left = much * (i == 0 ? 0.75 : 1.0) - h.z;
        if (left <= 0.0) continue;
        float r = (0.13 + 0.21 * h.x) * sqrt(smoothstep(0.0, 0.16, left));
        vec2 d = (fract(g) - 0.5 - (h.xy - 0.5) * 0.36) / r;
        d.x *= 1.0 + 0.16 * d.y;
        d.y *= 0.88;
        vec4 s = dropAt(d, r * size);
        if (s.z > best.z) best = s;
    }
    // Drops that run down, and the wet way behind them
    for (int i = 0; i < 2; i++) {
        float wide = i == 0 ? 0.135 : 0.082;
        float x = p.x / wide + float(i) * 5.7, column = floor(x);
        vec3 own = chances(vec2(column, 7.0 + float(i) * 19.0));
        float t = frameTimeCounter * (0.20 + 0.24 * own.x) + own.y * 10.0, run = fract(t);
        vec3 h = chances(vec2(column + float(i) * 40.0, mod(floor(t), 512.0)));
        if (h.z > much * 1.1) continue;
        // It sticks, gets loose and sticks again
        float y = 1.12 - 1.35 * (run + 0.035 * sin(run * 31.0 + h.y * 6.0));
        float r = 0.15 + 0.09 * h.y;
        vec2 d = vec2(fract(x) - 0.5 - (h.x - 0.5) * 0.4 - sin(p.y * 17.0 + h.y * 6.0) * 0.045, (p.y - y) / wide);
        vec4 s = dropAt(vec2(d.x, d.y * (d.y > 0.0 ? 0.62 : 0.95)) / r, r * wide);
        if (s.z > best.z) best = s;
        float w = r * 0.60 * (1.0 - d.y / 3.4);
        if (d.y > 0.0 && abs(d.x) < w && best.z <= 0.0) {
            float e = d.x / w, on = smoothstep(1.0, 0.6, abs(e)) * smoothstep(3.4, 1.0, d.y);
            best = vec4(-e * w * wide * 0.9 * on, 0.0, on * 0.5, 1.0 + 0.10 * e * on);
        }
    }
    return best;
}
