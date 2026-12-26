// Grass, flowers and leaves in the wind. The shadows use the same, or they would stand still.
vec3 wind(vec3 at, int kind, bool top, float open) {
    vec3 move = vec3(0.0);
    float t = frameTimeCounter, strong = (0.55 + 0.75 * rainStrength) * (0.15 + 0.85 * open * open);
#ifdef WAVING_PLANTS
    // 10003 stands on another plant: its lower half moves as well
    if (kind == 10002 && top || kind == 10003) {
        // Gusts run over the meadow, the blades tremble on their own
        float gust = sin(at.x * 0.23 + at.z * 0.17 - t * 1.25) * 0.5 + 0.5;
        float shake = sin(at.x * 1.7 + at.z * 2.3 + t * 3.1);
        move.xz = vec2(0.115, 0.05) * (gust * gust + 0.12) * strong + vec2(0.020, 0.028) * shake * strong;
        if (kind == 10003 && !top) move *= 0.5;
        move.y = -dot(move.xz, move.xz) * 0.9;
    }
#endif
#ifdef WAVING_LEAVES
    if (kind == 10004) {
        vec3 p = at * vec3(0.9, 1.1, 0.8) + t * vec3(1.3, 0.9, 1.1);
        move = vec3(sin(p.x + p.y), sin(p.z + p.x * 0.6) * 0.6, cos(p.z + p.y)) * 0.028 * strong;
    }
#endif
    return move;
}
