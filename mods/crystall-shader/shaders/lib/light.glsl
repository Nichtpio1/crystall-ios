// The colours of the day: they come from the height of the sun alone. Calculated once per corner, not per pixel.

struct Day {
    vec3 sun;      // towards the sun
    vec3 light;    // towards sun or moon, whichever shines
    vec3 direct;   // colour of that light
    vec3 ambient;  // light of the sky
    vec3 zenith;
    vec3 horizon;
    vec3 glow;     // around the sun
};

Day dayFor(vec3 sun, vec3 light, float rain) {
    Day d;
    d.sun = sun;
    d.light = light;
    float h = sun.y;
    float noon = smoothstep(0.02, 0.5, h);
    float day = smoothstep(-0.12, 0.16, h);
    float dusk = smoothstep(-0.22, 0.02, h) * (1.0 - smoothstep(0.06, 0.42, h));

    vec3 sunlight = mix(vec3(3.4, 1.25, 0.34), vec3(3.55, 3.2, 2.7), noon) * smoothstep(0.0, 0.1, h);
    vec3 moonlight = vec3(0.10, 0.155, 0.27) * smoothstep(0.0, 0.12, -h);
    d.direct = sunlight + moonlight;

    d.zenith = mix(vec3(0.0035, 0.0075, 0.021), vec3(0.042, 0.175, 0.60), day);
    d.zenith = mix(d.zenith, vec3(0.085, 0.13, 0.31), dusk * 0.75);
    d.horizon = mix(vec3(0.012, 0.021, 0.046), vec3(0.27, 0.53, 0.93), day);
    d.horizon = mix(d.horizon, vec3(0.47, 0.34, 0.37), dusk * 0.8);
    d.glow = mix(vec3(1.5, 0.52, 0.13) * dusk * 1.25, vec3(0.75, 0.68, 0.55), noon * day);
    d.ambient = mix(vec3(0.018, 0.028, 0.055), vec3(0.62, 0.80, 1.08), day);
    d.ambient = mix(d.ambient, vec3(0.36, 0.34, 0.46), dusk * 0.7);

    float wet = rain * 0.9;
    float bright = luma(d.horizon);
    d.zenith = mix(d.zenith, bright * vec3(0.36, 0.41, 0.48), wet);
    d.horizon = mix(d.horizon, bright * vec3(0.52, 0.57, 0.63), wet);
    d.ambient = mix(d.ambient, luma(d.ambient) * vec3(0.62, 0.68, 0.76), wet);
    d.direct *= 1.0 - wet;
    d.glow *= 1.0 - rain;
    return d;
}

vec3 skyAt(Day d, vec3 v) {
    float up = max(v.y, 0.0);
    float low = exp(-up * 4.6);
    vec3 c = mix(d.zenith, d.horizon, low * 0.92 + 0.08 * (1.0 - up));
    float s = max(dot(v, d.sun), 0.0);
    float s4 = sq(sq(s));
    c += d.glow * (s4 * 0.20 * exp(-up * 3.2) + sq(sq(s4)) * 0.22 * exp(-up * 1.6) + sq(sq(sq(sq(s4)))) * 0.35);
    // Under the horizon it is the haze over the land
    return c * (1.0 - 0.45 * smoothstep(0.0, 0.7, -v.y));
}
