// Water Waves //

#ifndef WAVE_FIELD_INCLUDED
#define WAVE_FIELD_INCLUDED

float waveViewDist = 0.0;

const mat2 waveRot1 = mat2(0.95533649, -0.29552021, 0.29552021, 0.95533649);
const mat2 waveRot2 = mat2(0.95533649, 0.29552021, -0.29552021, 0.95533649);

const float waveScale      = 0.025;
const float wavePomScale   = 10.0;
const float waveSmoothGain = 1.65;

// Wave settings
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
// squeezes the medium waves along z so the blobs turn into crest lines
float waveStretchScale() {
    return mix(1.0, 0.45, float(waveStretch));
}
vec2 waveShape(vec2 p, float tm) {
    float bend = (sin(p.x * 0.9 + p.y * 0.23 + tm * 0.15) + 0.6 * sin(p.x * 0.57 - p.y * 0.31 + 1.7 - tm * 0.11)) * 0.35 * float(waveStretch);
    return vec2(p.x * waveStretchScale(), p.y + bend);
}
// (s^2 + 1) / 2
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
vec3 waveMorphDir(float a, float b) {
    return vec3(cos(a), sin(a) * cos(b), sin(a) * sin(b));
}

vec3  waveM1, waveM2, waveM3;
float waveMorphAt = -1.0e9;
vec3 waveRipA1, waveRipA2, waveRipB1, waveRipB2;
vec2 waveRipWA, waveRipWB;

// Changing Ripples //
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

// only changes with time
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
    float along  = dot(posxz, d) - speed * frameTimeCounter;
    float across = dot(posxz, vec2(-d.y, d.x));
    return vec2(along * freq.x, across * freq.y) + offset;
}
vec2 waveRipUVA(vec2 posxz) {
    return waveRipUV(posxz, 1.19, vec2(0.0026, 0.0012), 0.8, vec2(0.0));
}
vec2 waveRipUVB(vec2 posxz) {
    return waveRipUV(posxz, 1.75, vec2(0.0022, 0.0010), 0.6, vec2(0.37, 0.61));
}

// the two mixes / weights come from waveMorphUpdate
float waveRipLayer(vec2 uv, vec3 m1, vec3 m2, vec2 w) {
    vec3 n = texture2D(noisetex, uv).rgb - 0.5;
    return 0.5 + dot(n, m1) * w.x + dot(n, m2) * w.y;
}

// a liiiiil' bit stronger on the medium crests and a liiiiiil' bit calmer in the troughs
float waveRipAmp(float hN) {
    return mix(0.7, 1.3, smoothstep(-1.8, 1.8, hN));
}
float waveRipCombine(float a, float b) {
    return (0.5 + ((a - 0.5) + (b - 0.5)) * 0.7071) * 0.3;
}


vec3 waveLayers(vec2 posxz, int mode) {
    posxz = vec2(posxz.y, -posxz.x);   // rotated the waves 90 degrees so the wave crests are perpendicular to the sun, I needed the wave crests to be more visible lol
    waveMorphUpdate();
    float time = frameTimeCounter * 0.5;
    float tm = frameTimeCounter;

    // Large waves
    float largeWave = 0.0;
    if (mode != 0) {
        vec2 largeWaveCoord = posxz * 0.003;
        largeWave = sin(largeWaveCoord.x * 2.0 + time * 0.4) *
                    cos(largeWaveCoord.y * 1.5 + time * 0.3) * 0.5;
    }

    // Medium waves
    vec2 movement = vec2(0.0, time * 0.0001 * 5.0) * 2.0 * 697.0;
    vec2 shaped = waveShape(posxz, tm);
    vec2 coord1 = shaped * 0.25 * waveRot1 * vec2(0.8, 1.0);
    vec2 coord2 = shaped * 0.25 * waveRot2 * vec2(1.0, 1.2);
    float noiseCoord1 = waveNoise((coord1 - movement) * 0.002, waveM1);
    float noiseCoord2 = waveNoise((coord2 + movement * 0.9) * 0.003, waveM2);
    // rounded off at the bottom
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

// Water surface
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
// cubic B-spline filtered noise from 4 bilinear reads, because bilinear leaves creases along the noise texels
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
    vec2 h0 = (i - 0.5 + w1 / g0) / res;
    vec2 h1 = (i + 1.5 + w3 / g1) / res;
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

// (GPU Gems 2, ch 20),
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
    vec2 G0 = d0 + d1;   // -0.5 to -0.75, never 0!!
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

void waveMediumSmooth(vec2 xz, out vec2 gLarge, out vec2 gMed, out float medHalf) {
    waveMorphUpdate();
    float time  = frameTimeCounter * 0.5;
    float tm    = frameTimeCounter;
    const float res = float(noiseTextureResolution);

    // Large waves
    float la = xz.x * 0.006 + time * 0.4;
    float lb = xz.y * 0.0045 + time * 0.3;
    gLarge = 0.5 * vec2(0.006 * cos(la) * cos(lb), -0.0045 * sin(la) * sin(lb));

    // bend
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
    // layer 1
    waveNoiseSmoothGrad(uv1, false, v, dx, dy);
    vec2 g1 = vec2(dot(dx, waveM1), dot(dy, waveM1)) * (waveSmoothGain * res);
    vec2 dn1 = 0.0005 * (0.8 * g1.x * waveRot1[0] + g1.y * waveRot1[1]);
    float n1 = 0.5 + dot(texture2D(noisetex, uv1).rgb - 0.5, waveM1) * 1.185;

    // layer 2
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
    vec2 xz = vec2(xzWorld.y, -xzWorld.x);
    vec3  fades = waveFades(waveViewDist);
    vec2 gLarge, gMed; float medHalf;
    waveMediumSmooth(xz, gLarge, gMed, medHalf);

    // Ripples
    float ripAmp = waveRipAmp((medHalf - waveMediumMeanSmooth) * waveScale / waveSigma) * float(rippleStrength);
    vec2  xzRip  = xz - gMed * 0.2;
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
    return vec4(-slope.y, slope.x, height, 0.0);
}

vec4 waveSurface(vec2 xz) {
    #ifdef waveSmoothing
    return waveSurfaceSmooth(xz);
    #else
    return waveSurfaceBilinear(xz);
    #endif
}

// Crest Glow //
// medium waves only
float waveMediumOnlySmooth(vec2 xz) {
    waveMorphUpdate();
    float time = frameTimeCounter * 0.5;
    float tm   = frameTimeCounter;
    vec2 movement = vec2(0.0, time * 0.0001 * 5.0) * 2.0 * 697.0;
    vec2 shaped = waveShape(xz, tm);
    float n1 = waveNoiseSmoothed((shaped * 0.25 * waveRot1 * vec2(0.8, 1.0) - movement) * 0.002, waveM1);
    float n2 = waveNoiseSmoothed((shaped * 0.25 * waveRot2 * vec2(1.0, 1.2) + movement * 0.9) * 0.003, waveM2);
    float crestIn = n2 * 6.5;
    crestIn = 0.5 * (crestIn + sqrt(crestIn * crestIn + 0.1225));
    return 0.5 * ((1.0 - n1 * 3.5) + pow(crestIn, waveCrestExp) * 1.2);
}
// large + medium waves
float waveMediumHeightSmooth(vec2 xz, vec3 fades) {
    float time = frameTimeCounter * 0.5;
    float largeWave = sin(xz.x * 0.006 + time * 0.4) * cos(xz.y * 0.0045 + time * 0.3) * 0.5;
    return largeWave * fades.x + waveMediumOnlySmooth(xz) * fades.y;
}
// the glow only needs the slope along the view direction
float waveGlowLeanCheap(vec2 xzWorld, vec3 worldDir) {
    vec3 fades = waveFades(waveViewDist);
    vec2 dirH  = worldDir.xz / max(length(worldDir.xz), 1e-4);
    const float e = 0.05;
    vec2 xz = vec2(xzWorld.y, -xzWorld.x);
    vec2 d  = vec2(dirH.y, -dirH.x) * e;
    float hF = waveMediumHeightSmooth(xz + d, fades);
    float hB = waveMediumHeightSmooth(xz - d, fades);
    float lean = (hF - hB) / (2.0 * e) * waveScale * inversesqrt(0.000464 + 0.000098);
    return clamp(lean / 8.0 + 0.5, 0.0, 1.0);
}

// how far the surface leans toward the camera
float waveGlowLean(vec4 smoothSurf, vec3 worldDir) {
    vec2 dirH = worldDir.xz / max(length(worldDir.xz), 1e-4);
    float lean = dot(smoothSurf.xy, dirH) * inversesqrt(0.000464 + 0.000098);
    return clamp(lean / 8.0 + 0.5, 0.0, 1.0);
}

// wave height and glow mask: colortex5.a
float wavePackHeightGlow(float h, float g) {
    return (floor(clamp(h, 0.0, 1.0) * 255.0 + 0.5) * 256.0 + floor(clamp(g, 0.0, 1.0) * 255.0 + 0.5)) / 65535.0;
}
vec2 waveUnpackHeightGlow(float a) {
    float v  = floor(a * 65535.0 + 0.5);
    float hi = floor(v / 256.0);
    return vec2(hi, v - hi * 256.0) / 255.0;
}

// slope variance the distance fades took out
float waveLostSlopeVar() {
    vec3 fades = waveFades(waveViewDist);
    return waveMediumSlopeVar * (1.0 - fades.y * fades.y) + waveRippleSlopeVar * (1.0 - fades.z * fades.z);
}

// Wave Steepness //
// full steepness up close, 1 between 24 and 96 blocks
float waveSteepAt(float dist) {
    float s = float(waveNormalStrength);
    return mix(s, min(s, 1.0), smoothstep(24.0, 96.0, dist));
}

vec3 waveNormalFromSlope(vec2 slope) {
    return normalize(vec3(-slope.x, 1.0, -slope.y));
}

// Parallax Occlusion //
float wavePomHeight(vec2 xz, float fadeMed) {
    return (waveLayers(xz, 0).y - waveMediumMean) * fadeMed * waveScale * wavePomScale;
}
const float wavePomSigma = waveSigmaPom * wavePomScale;

// height for the depth shading and crest glow
float waveHeightTo01(float h) {
    return clamp(h / (8.0 * waveSigma) + 0.5, 0.0, 1.0);
}

// Caustics //

const float causticFocusLevel = 4.0;
const float causticFocusRise  = 1.0;
// the stretch flattens the curvature along x, this makes up for it
const float causticStretch2 = mix(1.0, 0.45, float(waveStretch)) * mix(1.0, 0.45, float(waveStretch));
const float causticLapGain  = 5.36 / sqrt((3.0 * causticStretch2 * causticStretch2 + 2.0 * causticStretch2 + 3.0) / 8.0);

// average brightness at a focus strength
float causticMeanAtFocus(float D) {
    const float t[13] = float[13](1.000, 1.009, 1.037, 1.081, 1.125, 1.160, 1.186, 1.203, 1.212,
                                  1.215, 1.211, 1.202, 1.189);
    float x = clamp(D, 0.0, 11.999);
    int   i = int(x);
    return mix(t[i], t[i + 1], x - float(i));
}

// none right at the waterline
float causticAmount(float depth) {
    return float(causticStrength) * smoothstep(0.05, 0.5, depth) * exp(-max(depth - 6.0, 0.0) / 8.0);
}

float causticPattern(vec2 xzWorld, float D) {
    vec2 p = vec2(xzWorld.y, -xzWorld.x) * float(causticScale);
    const float e = 0.25;
    float h0  = waveMediumOnlySmooth(p);
    float lap = (waveMediumOnlySmooth(p + vec2(e, 0.0)) + waveMediumOnlySmooth(p - vec2(e, 0.0))
               + waveMediumOnlySmooth(p + vec2(0.0, e)) + waveMediumOnlySmooth(p - vec2(0.0, e))
               - 4.0 * h0) * waveScale / (e * e);
    float j = 1.0 + D * 0.25 * causticLapGain * lap;
    // capped at 2x brighter
    float I = (1.0 / max(abs(j), 0.5)) / causticMeanAtFocus(D);
    return mix(1.0, I, 0.65);
}

const float causticReflMean = 1.1528;   // average at that focus
float causticPatternReflected(vec2 xzWorld) {
    vec2 p = xzWorld * float(causticScale);
    const float e = 0.25;
    float h0  = waveLayers(p, 0).y;
    float lap = (waveLayers(p + vec2(e, 0.0), 0).y + waveLayers(p - vec2(e, 0.0), 0).y
               + waveLayers(p + vec2(0.0, e), 0).y + waveLayers(p - vec2(0.0, e), 0).y
               - 4.0 * h0) * waveScale / (e * e);
    float j = 1.0 + causticFocusLevel * 0.25 * causticLapGain * lap;
    return mix(1.0, (1.0 / max(abs(j), 0.5)) / causticReflMean, 0.65);
}

float causticLight(vec2 surfXZ, float depth, float dist) {
    // far away the pattern is smaller than a pixel and only shimmers
    float amt = causticAmount(depth) * (1.0 - smoothstep(32.0, 64.0, dist));
    if (amt <= 0.001) return 1.0;
    float D = causticFocusLevel * float(causticFocusMul) * (1.0 - exp(-depth / causticFocusRise));
    return mix(1.0, causticPattern(surfXZ, D), amt);
}

// light shafts
// Bilinear waves are fine for this I reckon, 2 reads instead of 8
const float causticShaftMean   = 0.5888;
const float causticShaftSpread = 0.3789;
float causticShaft(vec2 surfXZ, float depth) {
    float amt = causticAmount(depth);
    if (amt <= 0.001) return 1.0;
    float hn = (waveLayers(surfXZ * float(causticScale), 0).y - causticShaftMean) / causticShaftSpread;
    return mix(1.0, exp(0.12 * hn - 0.0072), amt);
}

#endif
