// Water Waves //
// large swell, two medium noise layers and ripples, with stretch and morphing on top
// needs noisetex and frameTimeCounter, set waveViewDist before sampling (distance fades)

#ifndef WAVE_FIELD_INCLUDED
#define WAVE_FIELD_INCLUDED

float waveViewDist = 0.0;

const mat2 waveRot1 = mat2(0.95533649, -0.29552021, 0.29552021, 0.95533649);
const mat2 waveRot2 = mat2(0.95533649, 0.29552021, -0.29552021, 0.95533649);

const float waveScale      = 0.025;   // 0.05 wave height times the 0.5 normal strength
const float wavePomScale   = 10.0;    // parallax height, same depth as the old parallax had
const float waveSmoothGain = 1.65;    // the B-spline flattens the noise, this brings it back

// Wave stats, measured over the noise texture
const float waveMediumMean       = 0.6002;
const float waveMediumMeanSmooth = 0.5956;
const float waveRippleMean       = 0.15;
const float waveSigmaPom         = 0.00958;   // medium waves only
#ifdef waveSmoothing
const float waveSigma              = 0.01161;
const float waveMediumSlopeVarBase = 0.000464;
const float waveRippleSlopeVar     = 0.000098 * (1.0 + 0.35 * float(rippleSharpness)) * float(rippleStrength) * float(rippleStrength);
#else
const float waveSigma              = 0.00969;
const float waveMediumSlopeVarBase = 0.000596;
const float waveRippleSlopeVar     = 0.000102 * (1.0 + 0.35 * float(rippleSharpness)) * float(rippleStrength) * float(rippleStrength);
#endif

// Wave Stretch //
// squeezes the medium waves along z so the blobs turn into crest lines, the sines bend them a bit
float waveStretchScale() {
    return mix(1.0, 0.45, float(waveStretch));
}
vec2 waveShape(vec2 p, float tm) {
    float bend = (sin(p.x * 0.9 + p.y * 0.23 + tm * 0.15) + 0.6 * sin(p.x * 0.57 - p.y * 0.31 + 1.7 - tm * 0.11)) * 0.35 * float(waveStretch);
    return vec2(p.x * waveStretchScale(), p.y + bend);
}
// squeezing x scales the slope variance by (s^2 + 1) / 2
#define waveMediumSlopeVar (waveMediumSlopeVarBase * (waveStretchScale() * waveStretchScale() + 1.0) * 0.5)

// distance fades, x = large, y = medium, z = ripples
vec3 waveFades(float viewDist) {
    #ifdef waveDistanceFade
        float fineFade   = smoothstep(18.0, 65.0, viewDist);
        float coarseFade = smoothstep(70.0, 170.0, viewDist);
        return vec3(1.0 - coarseFade * 0.35, 1.0 - fineFade * 0.65, 1.0 - fineFade * 0.90);
    #else
        return vec3(1.0 - smoothstep(30.0, 120.0, viewDist) * 0.6);
    #endif
}

// Morphing //
// blends the 3 noise channels with a slowly turning vector, the waves change shape as they move
vec3 waveMorphDir(float a, float b) {
    return vec3(cos(a), sin(a) * cos(b), sin(a) * sin(b));
}

vec3  waveM1, waveM2, waveM3;
float waveMorphAt = -1.0e9;
// ripple channel mixes and fade weights, only change with time so they're cached with the morph
vec3 waveRipA1, waveRipA2, waveRipB1, waveRipB2;
vec2 waveRipWA, waveRipWB;

// Evolving Ripples //
// both patterns come from one read, the three channels are separate noise so two channel mixes at
// right angles are two separate patterns
void waveRipSlices(float rate, float phase0, vec3 m, out vec3 m1, out vec3 m2, out vec2 w) {
    float ph = frameTimeCounter * rate + phase0;
    float i = floor(ph), f = ph - i;
    w  = vec2(cos(f * 1.5707963), sin(f * 1.5707963));
    vec3 b = normalize(cross(m, abs(m.z) < 0.9 ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0)));
    vec3 c = cross(m, b);
    float k = mod(i, 3.0);
    m1 = k < 0.5 ? m : (k < 1.5 ? b : c);
    m2 = k < 0.5 ? b : (k < 1.5 ? c : m);
}

// only changes with time, so once per pixel instead of every sample
void waveMorphUpdate() {
    float tm = frameTimeCounter;
    if (tm == waveMorphAt) return;
    waveMorphAt = tm;
    waveM1 = waveMorphDir(tm * 0.25,       tm * 0.17);
    waveM2 = waveMorphDir(tm * 0.21 + 1.7, tm * 0.13 + 0.6);
    waveM3 = waveMorphDir(tm * 0.31 + 3.1, tm * 0.19 + 2.2);
    waveRipSlices(0.6,  0.0, waveM3,     waveRipA1, waveRipA2, waveRipWA);
    waveRipSlices(0.75, 0.5, waveM3.zxy, waveRipB1, waveRipB2, waveRipWB);
}

float waveNoise(vec2 uv, vec3 m) {
    return 0.5 + dot(texture2D(noisetex, uv).rgb - 0.5, m);
}

// Ripples //
vec2 waveRipUV(vec2 posxz, float angle, vec2 freq, float speed, vec2 offset) {
    vec2 d = vec2(cos(angle), sin(angle));
    float along  = dot(posxz, d) - speed * frameTimeCounter;   // speed in blocks per second
    float across = dot(posxz, vec2(-d.y, d.x));
    return vec2(along * freq.x, across * freq.y) + offset;
}
vec2 waveRipUVA(vec2 posxz) {
    return waveRipUV(posxz, 1.19, vec2(0.0026, 0.0012), 0.8, vec2(0.0));
}
vec2 waveRipUVB(vec2 posxz) {
    return waveRipUV(posxz, 1.75, vec2(0.0022, 0.0010), 0.6, vec2(0.37, 0.61));
}

// one read per layer, the two mixes and weights come from waveMorphUpdate
float waveRipLayer(vec2 uv, vec3 m1, vec3 m2, vec2 w) {
    vec3 n = texture2D(noisetex, uv).rgb - 0.5;
    return 0.5 + dot(n, m1) * w.x + dot(n, m2) * w.y;
}

// a bit stronger on the medium crests and calmer in the troughs
float waveRipAmp(float hN) {
    return mix(0.7, 1.3, smoothstep(-1.8, 1.8, hN));
}
// 0.7071 keeps the contrast of a single layer
float waveRipCombine(float a, float b) {
    return (0.5 + ((a - 0.5) + (b - 0.5)) * 0.7071) * 0.3;
}

// Wave Direction //
const float waveDirC = cos(radians(float(waveDirection)));
const float waveDirS = sin(radians(float(waveDirection)));
vec2 waveRotIn(vec2 p) {
    return vec2(waveDirC * p.x + waveDirS * p.y, -waveDirS * p.x + waveDirC * p.y);
}
vec2 waveRotOut(vec2 g) {
    return vec2(waveDirC * g.x - waveDirS * g.y, waveDirS * g.x + waveDirC * g.y);
}

// The three wave layers, x = large, y = medium, z = ripples
// mode 0 is the medium waves only, for the parallax and caustics
vec3 waveLayers(vec2 posxz, int mode) {
    posxz = waveRotIn(posxz);
    waveMorphUpdate();
    float time = frameTimeCounter * 0.5;
    float tm = frameTimeCounter;

    // Large rolling waves
    float largeWave = 0.0;
    if (mode != 0) {
        vec2 largeWaveCoord = posxz * 0.003;
        largeWave = sin(largeWaveCoord.x * 2.0 + time * 0.4) *
                    cos(largeWaveCoord.y * 1.5 + time * 0.3) * 0.5;
    }

    // Medium detail waves
    vec2 movement = vec2(0.0, time * 0.0001 * 5.0) * 2.0 * 697.0;
    vec2 shaped = waveShape(posxz, tm);
    vec2 coord1 = shaped * 0.25 * waveRot1 * vec2(0.8, 1.0);
    vec2 coord2 = shaped * 0.25 * waveRot2 * vec2(1.0, 1.2);
    float noiseCoord1 = waveNoise((coord1 - movement) * 0.002, waveM1);
    float noiseCoord2 = waveNoise((coord2 + movement * 0.9) * 0.003, waveM2);
    // rounded off at the bottom, pow is infinitely steep at 0 and cut sharp little pits into the waves
    float crestIn = noiseCoord2 * 6.5;
    crestIn = 0.5 * (crestIn + sqrt(crestIn * crestIn + 0.1225));
    float mediumWave = (1.0 - noiseCoord1 * 3.5)
                     + (pow(crestIn, waveCrestExp) * 1.2);

    // Ripples
    float ripples = waveRippleMean;
    if (mode != 0) {
        float ripAmp = waveRipAmp((mediumWave * 0.5 - waveMediumMean) * waveScale / waveSigma) * float(rippleStrength);
        float r = waveRipCombine(waveRipLayer(waveRipUVA(posxz), waveRipA1, waveRipA2, waveRipWA),
                                 waveRipLayer(waveRipUVB(posxz), waveRipB1, waveRipB2, waveRipWB));
        ripples = waveRippleMean + (r - waveRippleMean) * ripAmp;
    }

    return vec3(largeWave, mediumWave * 0.5, ripples);
}

// Water surface, slope.xy and the height around the calm level in z
vec4 waveSurfaceBilinear(vec2 xz) {
    vec3 fades = waveFades(waveViewDist);
    vec3 l0 = waveLayers(xz, 1);
    float h0 = dot(l0, fades) * waveScale;
    float hx = dot(waveLayers(xz - vec2(0.25, 0.0), 1), fades) * waveScale;
    float hz = dot(waveLayers(xz - vec2(0.0, 0.25), 1), fades) * waveScale;
    float height = ((l0.y - waveMediumMean) * fades.y + (l0.z - waveRippleMean) * fades.z) * waveScale;
    return vec4((h0 - hx) * 4.0, (h0 - hz) * 4.0, height, 0.0);
}

// Smooth Waves //
// cubic B-spline filtered noise from 4 bilinear reads, bilinear leaves creases along the noise texels
vec3 waveNoiseSmooth(vec2 uv) {
    const float res = float(noiseTextureResolution);
    vec2 p  = uv * res - 0.5;
    vec2 i  = floor(p);
    vec2 f  = p - i;
    vec2 f2 = f * f;
    vec2 f3 = f2 * f;
    vec2 w0 = (1.0 - 3.0 * f + 3.0 * f2 - f3) / 6.0;
    vec2 w1 = (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0;
    vec2 w2 = (1.0 + 3.0 * f + 3.0 * f2 - 3.0 * f3) / 6.0;
    vec2 w3 = f3 / 6.0;
    vec2 g0 = w0 + w1;
    vec2 g1 = w2 + w3;
    vec2 h0 = (i - 0.5 + w1 / g0) / res;   // between texels i-1 and i
    vec2 h1 = (i + 1.5 + w3 / g1) / res;   // between texels i+1 and i+2
    return g0.y * (g0.x * texture2D(noisetex, h0).rgb + g1.x * texture2D(noisetex, vec2(h1.x, h0.y)).rgb)
         + g1.y * (g0.x * texture2D(noisetex, vec2(h0.x, h1.y)).rgb + g1.x * texture2D(noisetex, h1).rgb);
}

float waveNoiseSmoothed(vec2 uv, vec3 m) {
    return 0.5 + dot(waveNoiseSmooth(uv) - 0.5, m) * waveSmoothGain;
}

float waveRipLayerSmooth(vec2 uv, vec3 m1, vec3 m2, vec2 w) {
    vec3 n = waveNoiseSmooth(uv) - 0.5;
    return 0.5 + (dot(n, m1) * w.x + dot(n, m2) * w.y) * waveSmoothGain;
}

// Same with the gradient. The derivative weights pair up the same way (GPU Gems 2, ch 20),
// so each derivative is also 4 bilinear reads. dpx / dpy are per texel
void waveNoiseSmoothGrad(vec2 uv, bool needValue, out vec3 v, out vec3 dpx, out vec3 dpy) {
    const float res = float(noiseTextureResolution);
    vec2 p  = uv * res - 0.5;
    vec2 i  = floor(p);
    vec2 f  = p - i;
    vec2 f2 = f * f;
    vec2 f3 = f2 * f;
    vec2 w0 = (1.0 - 3.0 * f + 3.0 * f2 - f3) / 6.0;
    vec2 w1 = (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0;
    vec2 w2 = (1.0 + 3.0 * f + 3.0 * f2 - 3.0 * f3) / 6.0;
    vec2 w3 = f3 / 6.0;
    vec2 g0 = w0 + w1;
    vec2 g1 = w2 + w3;
    vec2 h0 = (i - 0.5 + w1 / g0) / res;
    vec2 h1 = (i + 1.5 + w3 / g1) / res;
    // d0, d1 <= 0 and d2, d3 >= 0
    vec2 d0 = -0.5 * (1.0 - f) * (1.0 - f);
    vec2 d1 = 1.5 * f2 - 2.0 * f;
    vec2 d3 = 0.5 * f2;
    vec2 G0 = d0 + d1;   // -0.5 to -0.75, never 0
    vec2 G1 = -G0;
    vec2 H0 = (i - 0.5 + d1 / G0) / res;
    vec2 H1 = (i + 1.5 + d3 / G1) / res;
    v = vec3(0.0);
    if (needValue) {
        v = g0.y * (g0.x * texture2D(noisetex, h0).rgb + g1.x * texture2D(noisetex, vec2(h1.x, h0.y)).rgb)
          + g1.y * (g0.x * texture2D(noisetex, vec2(h0.x, h1.y)).rgb + g1.x * texture2D(noisetex, h1).rgb);
    }
    dpx = G0.x * (g0.y * texture2D(noisetex, vec2(H0.x, h0.y)).rgb + g1.y * texture2D(noisetex, vec2(H0.x, h1.y)).rgb)
        + G1.x * (g0.y * texture2D(noisetex, vec2(H1.x, h0.y)).rgb + g1.y * texture2D(noisetex, vec2(H1.x, h1.y)).rgb);
    dpy = G0.y * (g0.x * texture2D(noisetex, vec2(h0.x, H0.y)).rgb + g1.x * texture2D(noisetex, vec2(h1.x, H0.y)).rgb)
        + G1.y * (g0.x * texture2D(noisetex, vec2(h0.x, H1.y)).rgb + g1.x * texture2D(noisetex, vec2(h1.x, H1.y)).rgb);
}

// Smooth water surface with exact slopes, each medium layer is read once instead of three times
// large + medium waves, smooth, with exact slopes
void waveMediumSmooth(vec2 xz, out vec2 gLarge, out vec2 gMed, out float medHalf) {
    waveMorphUpdate();
    float time  = frameTimeCounter * 0.5;
    float tm    = frameTimeCounter;
    const float res = float(noiseTextureResolution);

    // Large rolling waves
    float la = xz.x * 0.006 + time * 0.4;
    float lb = xz.y * 0.0045 + time * 0.3;
    gLarge = 0.5 * vec2(0.006 * cos(la) * cos(lb), -0.0045 * sin(la) * sin(lb));

    // stretch and bend, with their derivatives
    float sx = waveStretchScale();
    float k  = 0.35 * float(waveStretch);
    float ba = xz.x * 0.9 + xz.y * 0.23 + tm * 0.15;
    float bb = xz.x * 0.57 - xz.y * 0.31 + 1.7 - tm * 0.11;
    float bend = (sin(ba) + 0.6 * sin(bb)) * k;
    float bx = (0.9 * cos(ba) + 0.342 * cos(bb)) * k;
    float bz = (0.23 * cos(ba) - 0.186 * cos(bb)) * k;
    vec2 shaped = vec2(xz.x * sx, xz.y + bend);

    vec2 movement = vec2(0.0, time * 0.0001 * 5.0) * 2.0 * 697.0;
    vec2 uv1 = (shaped * 0.25 * waveRot1 * vec2(0.8, 1.0) - movement) * 0.002;
    vec2 uv2 = (shaped * 0.25 * waveRot2 * vec2(1.0, 1.2) + movement * 0.9) * 0.003;

    vec3 v, dx, dy;
    // layer 1, the height only needs its value roughly so that's one bilinear read
    waveNoiseSmoothGrad(uv1, false, v, dx, dy);
    vec2 g1 = vec2(dot(dx, waveM1), dot(dy, waveM1)) * (waveSmoothGain * res);
    vec2 dn1 = 0.0005 * (0.8 * g1.x * waveRot1[0] + g1.y * waveRot1[1]);
    float n1 = 0.5 + dot(texture2D(noisetex, uv1).rgb - 0.5, waveM1) * 1.185;

    // layer 2, goes through the crest curve so it needs its smooth value too
    waveNoiseSmoothGrad(uv2, true, v, dx, dy);
    float n2 = 0.5 + dot(v - 0.5, waveM2) * waveSmoothGain;
    vec2 g2 = vec2(dot(dx, waveM2), dot(dy, waveM2)) * (waveSmoothGain * res);
    vec2 dn2 = 0.00075 * (g2.x * waveRot2[0] + 1.2 * g2.y * waveRot2[1]);

    float cx   = n2 * 6.5;
    float cr   = sqrt(cx * cx + 0.1225);
    float soft = 0.5 * (cx + cr);
    float crestPow = pow(soft, waveCrestExp);
    float dCrest = 1.2 * waveCrestExp * crestPow / soft * 0.5 * (1.0 + cx / cr) * 6.5;
    medHalf = 0.5 * ((1.0 - n1 * 3.5) + crestPow * 1.2);
    vec2  dMs  = 0.5 * (-3.5 * dn1 + dCrest * dn2);
    gMed = vec2(dMs.x * sx + dMs.y * bx, dMs.y * (1.0 + bz));
}

vec4 waveSurfaceSmooth(vec2 xzWorld) {
    vec2 xz = waveRotIn(xzWorld);
    vec3  fades = waveFades(waveViewDist);
    vec2 gLarge, gMed; float medHalf;
    waveMediumSmooth(xz, gLarge, gMed, medHalf);

    // Ripples, they ride on the medium waves: a bit stronger toward the crests
    float ripAmp = waveRipAmp((medHalf - waveMediumMeanSmooth) * waveScale / waveSigma) * float(rippleStrength);
    vec2  xzRip  = xz - gMed * 0.2;
    // slope is a difference over ripStep, a quarter block (Ripple Sharpness 0) softens them, a small step
    // keeps them crisp
    float ripStep = mix(0.25, 0.03, float(rippleSharpness));
    float r0 = waveRipCombine(waveRipLayerSmooth(waveRipUVA(xzRip), waveRipA1, waveRipA2, waveRipWA),
                              waveRipLayerSmooth(waveRipUVB(xzRip), waveRipB1, waveRipB2, waveRipWB));
    float rx = waveRipCombine(waveRipLayerSmooth(waveRipUVA(xzRip - vec2(ripStep, 0.0)), waveRipA1, waveRipA2, waveRipWA),
                              waveRipLayerSmooth(waveRipUVB(xzRip - vec2(ripStep, 0.0)), waveRipB1, waveRipB2, waveRipWB));
    float rz = waveRipCombine(waveRipLayerSmooth(waveRipUVA(xzRip - vec2(0.0, ripStep)), waveRipA1, waveRipA2, waveRipWA),
                              waveRipLayerSmooth(waveRipUVB(xzRip - vec2(0.0, ripStep)), waveRipB1, waveRipB2, waveRipWB));
    vec2 gRip = vec2(r0 - rx, r0 - rz) / ripStep * ripAmp;

    vec2 slope = (gLarge * fades.x + gMed * fades.y + gRip * fades.z) * waveScale;
    float height = ((medHalf - waveMediumMeanSmooth) * fades.y + (r0 - waveRippleMean) * ripAmp * fades.z) * waveScale;
    return vec4(waveRotOut(slope), height, 0.0);   // slope back to world directions
}

vec4 waveSurface(vec2 xz) {
    #ifdef waveSmoothing
    return waveSurfaceSmooth(xz);
    #else
    return waveSurfaceBilinear(xz);
    #endif
}

// Crest Glow //
// large + medium waves, smooth, height only, for the crest glow with Wave Smoothing off
float waveMediumHeightSmooth(vec2 xz, vec3 fades) {
    waveMorphUpdate();
    float time = frameTimeCounter * 0.5;
    float tm   = frameTimeCounter;
    float largeWave = sin(xz.x * 0.006 + time * 0.4) * cos(xz.y * 0.0045 + time * 0.3) * 0.5;
    vec2 movement = vec2(0.0, time * 0.0001 * 5.0) * 2.0 * 697.0;
    vec2 shaped = waveShape(xz, tm);
    float n1 = waveNoiseSmoothed((shaped * 0.25 * waveRot1 * vec2(0.8, 1.0) - movement) * 0.002, waveM1);
    float n2 = waveNoiseSmoothed((shaped * 0.25 * waveRot2 * vec2(1.0, 1.2) + movement * 0.9) * 0.003, waveM2);
    float crestIn = n2 * 6.5;
    crestIn = 0.5 * (crestIn + sqrt(crestIn * crestIn + 0.1225));
    float medHalf = 0.5 * ((1.0 - n1 * 3.5) + pow(crestIn, waveCrestExp) * 1.2);
    return largeWave * fades.x + medHalf * fades.y;
}
// the glow only needs the slope along the view direction, so 2 samples instead of a full slope
float waveGlowLeanCheap(vec2 xzWorld, vec3 worldDir) {
    vec3 fades = waveFades(waveViewDist);
    vec2 dirH  = worldDir.xz / max(length(worldDir.xz), 1e-4);
    const float e = 0.05;
    float hF = waveMediumHeightSmooth(waveRotIn(xzWorld + dirH * e), fades);
    float hB = waveMediumHeightSmooth(waveRotIn(xzWorld - dirH * e), fades);
    float lean = (hF - hB) / (2.0 * e) * waveScale * inversesqrt(0.000464 + 0.000098);
    return clamp(lean / 8.0 + 0.5, 0.0, 1.0);
}

// how far the surface leans toward the camera, from the smooth slope. The bilinear normal jumps at every
// noise texel and gave the glow hard edges. In standard deviations, -4..4 packed into 0..1
float waveGlowLean(vec4 smoothSurf, vec3 worldDir) {
    vec2 dirH = worldDir.xz / max(length(worldDir.xz), 1e-4);
    float lean = dot(smoothSurf.xy, dirH) * inversesqrt(0.000464 + 0.000098);
    return clamp(lean / 8.0 + 0.5, 0.0, 1.0);
}

// wave height and glow mask share colortex5.a, 8 bits each (RGBA16)
float wavePackHeightGlow(float h, float g) {
    return (floor(clamp(h, 0.0, 1.0) * 255.0 + 0.5) * 256.0 + floor(clamp(g, 0.0, 1.0) * 255.0 + 0.5)) / 65535.0;
}
vec2 waveUnpackHeightGlow(float a) {
    float v  = floor(a * 65535.0 + 0.5);
    float hi = floor(v / 256.0);
    return vec2(hi, v - hi * 256.0) / 255.0;
}

// slope variance the distance fades took out, the sun reflection widens by it
float waveLostSlopeVar() {
    vec3 fades = waveFades(waveViewDist);
    return waveMediumSlopeVar * (1.0 - fades.y * fades.y) + waveRippleSlopeVar * (1.0 - fades.z * fades.z);
}

// Wave Steepness //
// full steepness up close, back to 1 between 24 and 96 blocks. Far away a few wave faces share a pixel,
// a steep normal made the reflection jump around every frame and TAA smeared it into blur
float waveSteepAt(float dist) {
    float s = float(waveNormalStrength);
    return mix(s, min(s, 1.0), smoothstep(24.0, 96.0, dist));
}

// world normal from slopes, y up
vec3 waveNormalFromSlope(vec2 slope) {
    return normalize(vec3(-slope.x, 1.0, -slope.y));
}

// Parallax Occlusion //
// medium fade passed in so the parallax loop works it out once
float wavePomHeight(vec2 xz, float fadeMed) {
    return (waveLayers(xz, 0).y - waveMediumMean) * fadeMed * waveScale * wavePomScale;
}
const float wavePomSigma = waveSigmaPom * wavePomScale;

// Caustics //
// normal at full strength and detail, the light shaft caustics use it
vec3 waveCausticNormal(vec2 xz) {
    float h0 = dot(waveLayers(xz, 1), vec3(1.0));
    float hx = dot(waveLayers(xz - vec2(0.25, 0.0), 1), vec3(1.0));
    float hz = dot(waveLayers(xz - vec2(0.0, 0.25), 1), vec3(1.0));
    return normalize(vec3(vec2(h0 - hx, h0 - hz) * 4.0 * 0.05, 1.0));
}

// Light focuses where the surface curves like a lens: 1 / (1 + depth * (1 - 1/1.333) * curvature),
// at 1.5 blocks deep. The curvature is boosted so these gentle waves still focus, mean is 1
float waveCausticIntensity(vec2 xz) {
    const float e = 0.25;
    float h   = waveLayers(xz, 0).y;
    float lap = (waveLayers(xz + vec2(e, 0.0), 0).y + waveLayers(xz - vec2(e, 0.0), 0).y
               + waveLayers(xz + vec2(0.0, e), 0).y + waveLayers(xz - vec2(0.0, e), 0).y
               - 4.0 * h) * waveScale / (e * e);
    // the stretch flattens the curvature along x, this makes up for it
    float s2 = waveStretchScale() * waveStretchScale();
    float lapGain = 5.36 / sqrt((3.0 * s2 * s2 + 2.0 * s2 + 3.0) / 8.0);
    float j = clamp(1.0 + 0.37 * lapGain * lap, 0.3, 3.0);
    // pulled toward 1, full strength focusing looks like bright blotches on the floor
    return clamp(mix(1.0, (1.0 / j) / 1.0452, 0.55), 0.6, 1.8);
}

#endif
