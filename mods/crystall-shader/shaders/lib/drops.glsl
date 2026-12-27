// Water on the view: after diving it runs down in streaks and beads and is gone within seconds, and a little of it lands
// there when one looks up into the rain. Nothing is painted on the picture: the water only bends what lies behind it.
// Needs: uniform sampler2D noisetex

// How thick the water is at a place of the screen (its height is 1). much: 1 just out of the water, 0 dry
float film(vec2 p, float much, float fall) {
    // Streaks that run down, longer than they are wide
    float streaks = textureLod(noisetex, vec2(p.x * 0.95, (p.y + fall) * 0.24), 0.0).r;
    // Beads between them, which fall more slowly
    float beads = textureLod(noisetex, vec2(p.x * 0.75 + 0.31, (p.y + fall * 0.35) * 0.60), 0.0).g;
    // The less water there is, the higher a place has to stand in the noise to be wet
    float dry = 1.0 - much * 0.34;
    return smoothstep(dry, dry + 0.30, streaks) + 0.5 * smoothstep(dry + 0.04, dry + 0.30, beads * 0.6 + streaks * 0.4);
}

// How far the view is bent at a place
vec2 bent(vec2 p, float much, float fall) {
    vec2 e = vec2(0.010, 0.0);
    return vec2(film(p + e.xy, much, fall) - film(p - e.xy, much, fall), film(p + e.yx, much, fall) - film(p - e.yx, much, fall)) * 0.042;
}
