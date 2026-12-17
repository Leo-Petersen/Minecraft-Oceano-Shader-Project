// Water Surface //
// rain ripples, the waves themselves are in waveField.glsl

#ifndef WATER_BUMP_INCLUDED
#define WATER_BUMP_INCLUDED

#include "/lib/waveField.glsl"

// Rain Ripples //
float rainRipple(vec2 uv, float t) {
    vec2 id = floor(uv);
    vec2 gv = fract(uv) - 0.5;
    float n = fract(sin(dot(id, vec2(127.1, 311.7))) * 43758.5453);
    float life = fract(t + n);
    float d    = length(gv);
    float front = life * 0.7;
    float ring = sin(40.0 * (d - front));
    float mask = smoothstep(0.5, 0.0, d)
               * (1.0 - life)
               * smoothstep(front + 0.08, front, d);
    return ring * mask;
}

float rainRippleHeight(vec2 xz, float t) {
    return (rainRipple(xz * 1.4, t) + rainRipple(xz * 1.4 + 41.7, t * 1.17) * 0.7) * 0.004;
}

// slope of the rain rings, strength = rain amount and distance fade
vec2 rainRippleSlope(vec2 xz, float t, float strength) {
    if (strength < 0.001) return vec2(0.0);
    const float e = 0.01;
    float h0 = rainRippleHeight(xz, t);
    float hx = rainRippleHeight(xz + vec2(e, 0.0), t);
    float hz = rainRippleHeight(xz + vec2(0.0, e), t);
    return vec2(hx - h0, hz - h0) / e * strength;
}

// tangent space wave normal for the hand water
vec3 getWaveHeight(vec2 posxz, float iswater, float randangle, float viewDist) {
    if (iswater < 0.5) return vec3(0.0, 0.0, 1.0);
    waveViewDist = viewDist;
    // * 2, waveScale has the 0.5 normal strength in it already
    return normalize(vec3(waveSurface(posxz).xy * 2.0, 1.0));
}

#endif
