// Clouds: heaps with a flat base, round tops and frayed edges. Their shape is ready in the noise texture (red: heaps,
// green: small balls, both evenly spread), so a look into empty air costs one read and only a look into a cloud costs more.
// Needs: uniform sampler2D noisetex

const float CLOUD_THICK = 120.0;
const int CLOUD_STEPS = 12;

vec2 cloudWind() { return vec2(frameTimeCounter * 1.7, frameTimeCounter * 0.6); }

// How much of the sky is covered around a place: some hours are clear, others are not
float cloudWeather(vec2 at, float rain) {
    float w = textureLod(noisetex, (at + cloudWind() * 0.8) * 0.000083 + 0.37, 0.0).r;
    return mix(0.26 + 0.30 * w, 0.90, rain);
}

// Over 0 where a cloud stands, 1 in its middle
float cloudHeap(vec2 at, float cover) {
    float n = textureLod(noisetex, (at + cloudWind()) * 0.00106, 0.0).r;
    return (n - 1.0 + cover) / cover;
}

// h: 0 at the base, 1 at the highest top
// detail: how much of the smallest shapes a walk can show, 1 all of them
float cloudAt(vec3 p, float h, float cover, bool fine, float detail) {
    float heap = cloudHeap(p.xz, cover);
    // The middle of a heap grows highest
    float d = heap * 1.25 - h * h * 1.05 - h * 0.12;
    // The base hangs lower in some places than in others
    if (fine && h < 0.34) h -= 0.26 * textureLod(noisetex, (p.xz + cloudWind()) * 0.0041, 0.0).g * smoothstep(0.34, 0.12, h);
    d = min(d, h * 7.0 + 0.55 * step(0.34, h));
    if (!fine || d <= 0.0) return clamp(d * 1.6, 0.0, 1.0);
    // Balls on balls. Two looks that lean against each other, or one would see the slant
    vec2 at = p.xz + cloudWind() * 1.15;
    float balls = textureLod(noisetex, at * 0.0023 + p.y * vec2(0.0019, 0.0011), 0.0).g + textureLod(noisetex, at.yx * 0.0031 - p.y * vec2(0.0023, 0.0027), 0.0).g;
    d -= (2.0 - balls) * (0.20 + 0.16 * h);
    if (d > 0.0 && d < 0.35) d -= mix(0.45, 1.0 - textureLod(noisetex, at * 0.0117 + p.y * vec2(0.0071, -0.0093), 0.0).g, detail) * 0.16;
    return clamp(d * 3.2, 0.0, 1.0);
}

// rgb: light of the clouds, a: how much of the sky behind is left
vec4 clouds(Day day, vec3 eye, vec3 v, float noise, float rain, int steps) {
#if CLOUDS == 0
    return vec4(0.0, 0.0, 0.0, 1.0);
#else
    // A look straight ahead stays at its height: from between the clouds it goes through them like every other one
    float slope = v.y < 0.0 ? min(v.y, -0.0005) : max(v.y, 0.0005);
    float a = (CLOUD_HEIGHT - eye.y) / slope, b = (CLOUD_HEIGHT + CLOUD_THICK - eye.y) / slope;
    float start = max(min(a, b), 0.0), end = max(a, b);
    if (end <= 0.0 || start > 9000.0) return vec4(0.0, 0.0, 0.0, 1.0);
    float towards = dot(v, day.light);
    // Edges against the sun shine
    float phase = 0.70 + 0.45 * sq(sq(max(towards, 0.0))) + 1.7 * pow(max(towards, 0.0), 36.0);
    vec3 sunlit = day.direct * phase * 0.92;
    vec3 below = day.ambient * 0.30 + day.horizon * 0.07, above = day.ambient * 0.62 + day.horizon * 0.08;
    float away = exp(-start * 0.00042);
    vec3 middle = eye + v * (start + 60.0);
    float cover = cloudWeather(middle.xz, rain);
#if CLOUDS == 1
    vec3 p = eye + v * start;
    float d = cloudHeap(p.xz, cover) * 1.5 - (1.0 - textureLod(noisetex, p.xz * 0.0031, 0.0).g) * 0.5;
    float thick = clamp(cloudHeap(p.xz + day.light.xz * 60.0, cover), 0.0, 1.0);
    float full = smoothstep(0.0, 0.5, d) * away;
    return vec4((sunlit * exp(-thick * 1.9) + mix(above, below, thick)) * full, 1.0 - full);
#else
    // Among the clouds the near ones count: short steps first, then longer ones, and the last fade away
    bool among = start <= 0.0;
    end = min(end, among ? 1000.0 : start + CLOUD_THICK * 3.5);
    // A flat look goes a long way through the clouds: more steps there, or the far ones turn into dots
    int count = int(float(steps) * (1.0 + 0.7 * (1.0 - smoothstep(0.08, 0.5, abs(v.y)))));
    float stride = (end - start) / float(count);
    // What is smaller than a step would only flicker
    float detail = clamp(11.0 / stride, 0.0, 1.0), t = 0.0, even = stride;
    float left = 1.0;
    vec3 sum = vec3(0.0);
    for (int i = 0; i < count; i++) {
        t = (float(i) + noise) * even;
        if (among) {
            float part = t / end;
            t *= part;
            stride = even * max(2.0 * part, 0.1);
        }
        vec3 p = eye + v * (start + t);
        float h = (p.y - CLOUD_HEIGHT) / CLOUD_THICK;
        float d = cloudAt(p, h, cover, true, detail);
        if (among) d *= 1.0 - smoothstep(450.0, 1000.0, t);
        if (d > 0.0) {
            // What lies between here and the sun
            float over = 0.0;
            vec3 q = p + day.light * 11.0;
            over += cloudAt(q, (q.y - CLOUD_HEIGHT) / CLOUD_THICK, cover, true, detail) * 14.0;
            q = p + day.light * 34.0;
            over += cloudAt(q, (q.y - CLOUD_HEIGHT) / CLOUD_THICK, cover, false, detail) * 34.0;
            float through = exp(-d * stride * 0.070);
            // Light that is thrown about inside reaches further than the straight one
            float sun = 0.80 * exp(-over * 0.075) + 0.20 * exp(-over * 0.016);
            // Under a thick heap it is darker than under a thin one, and in a hollow darker than on a ball
            float roof = clamp(cloudHeap(p.xz, cover) * 1.3 - h, 0.0, 1.0);
            vec3 c = sunlit * sun * (0.55 + 0.45 * clamp(d * 2.0 + h, 0.0, 1.0)) + mix(above, below * (1.0 - 0.38 * roof), clamp(roof * 1.5, 0.0, 1.0)) * (0.80 + 0.20 * d);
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

// For mirrors: one layer, two reads
vec3 cloudsFlat(Day day, vec3 eye, vec3 v, vec3 sky, float rain) {
#if CLOUDS > 0
    if (v.y > 0.03) {
        float t = max(CLOUD_HEIGHT + 20.0 - eye.y, 1.0) / v.y;
        vec2 at = eye.xz + v.xz * t;
        float full = smoothstep(0.10, 0.55, cloudHeap(at, cloudWeather(at, rain))) * exp(-t * 0.00030);
        return mix(sky, day.direct * 0.42 + day.ambient * 0.62, full * 0.92);
    }
#endif
    return sky;
}
