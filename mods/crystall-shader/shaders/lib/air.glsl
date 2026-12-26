// Distance: haze in the air, the end of the world one can see, water, lava and powder snow in front of the eyes.
// Needs lib/light.glsl

vec3 waterFar(Day day, float open) {
    return vec3(0.010, 0.060, 0.085) * (luma(day.ambient) * 1.1 + luma(day.direct) * 0.28) * open + vec3(0.0006, 0.0022, 0.0034);
}

vec3 throughAir(vec3 c, Day day, vec3 p, float open) {
    float away = length(p);
    if (isEyeInWater == 1) {
        vec3 keep = exp(-away * vec3(0.17, 0.052, 0.040) / WATER_CLEAR);
        return c * keep + waterFar(day, max(open, 0.05)) * (1.0 - keep);
    }
    if (isEyeInWater == 2) return mix(vec3(1.1, 0.23, 0.02), c, exp(-away * 1.6));
    if (isEyeInWater == 3) return mix(vec3(0.7, 0.8, 0.95) * 0.7, c, exp(-away * 1.3));
#if defined OVERWORLD
    vec3 v = p / max(away, 0.001);
    vec3 haze = skyAt(day, vec3(v.x, max(v.y, 0.02), v.z)) ;
    float air = 1.0 - exp(-away * (0.0011 + 0.0075 * rainStrength) * FOG * open);
    float edge = smoothstep(0.72, 0.985, length(p.xz) / far);
    c = mix(c, haze * mix(0.06, 1.0, open), max(air, edge));
#elif defined NETHER
    vec3 haze = linear(fogColor) * 1.5 + vec3(0.03, 0.006, 0.002);
    c = mix(c, haze, 1.0 - exp(-pow(away / min(far, 160.0), 1.5) * 3.0 * max(FOG, 0.4)));
#else
    c = mix(c, vec3(0.030, 0.018, 0.050), smoothstep(0.5, 1.0, length(p.xz) / far) * 0.9);
#endif
    if (blindness > 0.0) c *= mix(1.0, exp(-away * 0.7), blindness);
    return c;
}
