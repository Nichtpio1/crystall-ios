// From light to the screen. The curve is Krzysztof Narkowicz's fit of the ACES film curve.
vec3 tone(vec3 c) {
    c *= 0.62 * BRIGHTNESS;
    c = clamp((c * (2.51 * c + 0.03)) / (c * (2.43 * c + 0.59) + 0.14), 0.0, 1.0);
    c = mix(vec3(luma(c)), c, SATURATION);
    return pow(max(c, 0.0), vec3(1.0 / 2.2));
}
