// Clouds. The shape is ready in the noise texture (red: heaps, green: their edges), so one look costs one or two reads.
// Needs: uniform sampler2D noisetex

const float CLOUD_THICK = 70.0;

float cloudHeap(vec2 at, float rain) {
    vec2 wind = vec2(frameTimeCounter * 1.6, frameTimeCounter * 0.5);
    float n = textureLod(noisetex, (at + wind) * 0.00042, 0.0).r;
    float large = textureLod(noisetex, (at + wind * 0.7) * 0.00009 + 0.37, 0.0).r;
    return n * 0.72 + large * 0.42 - mix(0.57, 0.40, rain);
}

float cloudAt(vec3 p, float rain, bool fine) {
    float h = (p.y - CLOUD_HEIGHT) / CLOUD_THICK;
    if (h <= 0.0 || h >= 1.0) return 0.0;
    float d = cloudHeap(p.xz, rain);
    // Flat below, round above
    d -= h * h * 0.30 + sq(max(0.16 - h, 0.0) * 3.2);
    if (fine && d > -0.02) d -= (textureLod(noisetex, p.xz * 0.0031 + vec2(p.y * 0.0043, frameTimeCounter * 0.0007), 0.0).g) * 0.17;
    return clamp(d * 5.5, 0.0, 1.0);
}

// rgb: light of the clouds, a: how much of the sky behind is left
vec4 clouds(Day day, vec3 eye, vec3 v, float noise, float rain, int steps) {
#if CLOUDS == 0
    return vec4(0.0, 0.0, 0.0, 1.0);
#else
    float a = (CLOUD_HEIGHT - eye.y) / v.y, b = (CLOUD_HEIGHT + CLOUD_THICK - eye.y) / v.y;
    float start = max(min(a, b), 0.0), end = max(a, b);
    if (end <= 0.0 || abs(v.y) < 0.012 || start > 5200.0) return vec4(0.0, 0.0, 0.0, 1.0);
    float towards = dot(v, day.light);
    // Edges against the sun shine
    float phase = 0.62 + 0.55 * sq(sq(max(towards, 0.0))) + 1.5 * pow(max(towards, 0.0), 40.0);
    vec3 sunlit = day.direct * phase * 0.62, shade = day.ambient * 0.78 + day.horizon * 0.10;
    float away = exp(-start * 0.00042);
#if CLOUDS == 1
    vec3 p = eye + v * start;
    float d = clamp(cloudHeap(p.xz, rain) * 5.0 - textureLod(noisetex, p.xz * 0.0031, 0.0).g * 0.6, 0.0, 1.0);
    float thick = clamp(cloudHeap(p.xz + day.light.xz * 70.0, rain) * 4.0, 0.0, 1.0);
    float cover = smoothstep(0.0, 0.7, d) * away;
    return vec4((sunlit * exp(-thick * 1.9) + shade) * cover, 1.0 - cover);
#else
    end = min(end, start + CLOUD_THICK * 5.0);
    float stride = (end - start) / float(steps);
    float left = 1.0;
    vec3 sum = vec3(0.0);
    for (int i = 0; i < steps; i++) {
        vec3 p = eye + v * (start + (float(i) + noise) * stride);
        float d = cloudAt(p, rain, true);
        if (d > 0.0) {
            float h = (p.y - CLOUD_HEIGHT) / CLOUD_THICK;
            float over = cloudAt(p + day.light * 16.0, rain, false) + 0.8 * cloudAt(p + day.light * 40.0, rain, false);
            float through = exp(-d * stride * 0.075);
            vec3 c = sunlit * (0.80 * exp(-over * 2.1) + 0.20 * exp(-over * 0.5)) * (0.72 + 0.28 * h) + shade * (0.55 + 0.45 * h);
            sum += c * left * (1.0 - through);
            left *= through;
            if (left < 0.03) break;
        }
    }
    left = clamp((left - 0.03) / 0.97, 0.0, 1.0);
    return vec4(sum * away, 1.0 - (1.0 - left) * away);
#endif
#endif
}

// For reflections: one layer, one read
vec3 cloudsFlat(Day day, vec3 eye, vec3 v, vec3 sky, float rain) {
#if CLOUDS > 0
    if (v.y > 0.03) {
        float t = (CLOUD_HEIGHT + 20.0 - eye.y) / v.y;
        float cover = smoothstep(0.02, 0.24, cloudHeap(eye.xz + v.xz * t, rain)) * exp(-t * 0.00042);
        return mix(sky, day.direct * 0.40 + day.ambient * 0.72, cover * 0.9);
    }
#endif
    return sky;
}
