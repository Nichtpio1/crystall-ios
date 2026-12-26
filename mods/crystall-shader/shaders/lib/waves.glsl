// The surface of water: waves of different length, each as fast as physics wants it (long ones overtake short ones).
// Gives the slope in x and z; waves that are smaller than a pixel are left out and make the surface rougher instead.
// Needs: uniform sampler2D noisetex (blue and alpha: the slope of small ripples)

const int WAVES = 9;

vec3 waveSlope(vec2 at, float pixel, float strength) {
    vec2 slope = vec2(0.0);
    float rough = 0.0;
    float k = 0.62;             // 2 pi / length: from ten blocks down to half a block
    float steep = 0.052;
    float turn = 0.4;
    // Large slow noise bends the waves, or they would look like corrugated iron
    vec2 bend = textureLod(noisetex, at * 0.0037 + frameTimeCounter * 0.0006, 0.0).rg - 0.5;
    at += bend * 5.0;
    for (int i = 0; i < WAVES; i++) {
        vec2 dir = vec2(cos(turn), sin(turn));
        float keep = 1.0 - smoothstep(0.6, 2.4, k * pixel);
        float phase = dot(at, dir) * k - sqrt(9.81 * k) * frameTimeCounter * 0.72 + float(i * i) * 1.7;
        float c = cos(phase), s = sin(phase);
        // Sharper on top than at the bottom, like real ones
        slope += dir * (c * (1.0 + 0.45 * s)) * steep * keep;
        rough += sq(steep) * (1.0 - keep);
        k *= 1.46;
        steep *= 0.92;
        turn += 2.17 - 0.33 * float(i % 3);
    }
    float near = 1.0 - smoothstep(0.02, 0.12, pixel);
    if (near > 0.0) {
        vec2 a = textureLod(noisetex, at * 0.105 + vec2(0.021, 0.034) * frameTimeCounter, 0.0).ba - 0.5;
        vec2 b = textureLod(noisetex, at.yx * 0.171 + vec2(-0.037, 0.018) * frameTimeCounter, 0.0).ab - 0.5;
        slope += (a + b) * 0.115 * near;
    }
    rough += 0.004 * (1.0 - near);
    return vec3(slope * strength, sqrt(rough) * strength);
}

// Light gathered by the waves on the ground: bright lines where two moving patterns meet
float caustics(vec2 at) {
    float t = frameTimeCounter;
    vec2 a = textureLod(noisetex, at * 0.061 + vec2(0.011, 0.017) * t, 0.0).ba - 0.5;
    vec2 b = textureLod(noisetex, at.yx * 0.083 + vec2(-0.015, 0.012) * t, 0.0).ab - 0.5;
    float l = 1.0 - clamp(length(a + b) * 3.6, 0.0, 1.0);
    return 0.62 + 2.6 * l * l * l;
}
