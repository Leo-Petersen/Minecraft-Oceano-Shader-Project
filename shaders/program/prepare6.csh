// Sky Ambient //
// projects the sky and the ground bounce onto 9 SH coefficients, irradiance
// am_img texels 12..20 = SH coefficients, 21 = up luminance
layout(local_size_x = 64, local_size_y = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);

#include "/lib/settings.glsl"

uniform sampler2D colortex14;   // transmittance + multiple scattering LUTs
uniform sampler2D colortex15;   // sky-view LUT
uniform mat4 gbufferModelViewInverse;
uniform vec3 sunPosition;
uniform float viewWidth;
uniform float viewHeight;
uniform float rainStrength;

layout(rgba32f) uniform image2D am_img;

#include "/lib/atmosphereLUT.glsl"

#define SKY_SH_N 512   // directions, 8 per thread

shared vec3  shUp[64 * 9];
shared float shLow[64 * 9];
shared vec3  shCos[64];

void shBasis(vec3 d, out float b[9]) {
    b[0] = 0.282095;
    b[1] = 0.488603 * d.y;
    b[2] = 0.488603 * d.z;
    b[3] = 0.488603 * d.x;
    b[4] = 1.092548 * d.x * d.y;
    b[5] = 1.092548 * d.y * d.z;
    b[6] = 0.315392 * (3.0 * d.z * d.z - 1.0);
    b[7] = 1.092548 * d.x * d.z;
    b[8] = 0.546274 * (d.x * d.x - d.y * d.y);
}

void main() {
#ifdef OVERWORLD
    uint id = gl_LocalInvocationID.x;
    vec2 res = vec2(viewWidth, viewHeight);
    vec3 sunTrue = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    atmWantBand = false;

    vec3  up[9];
    float lo[9];
    for (int k = 0; k < 9; k++) { up[k] = vec3(0.0); lo[k] = 0.0; }
    vec3 cosSum = vec3(0.0);

    for (int i = 0; i < SKY_SH_N / 64; i++) {
        // fibonacci sphere
        float n  = float(int(id) * (SKY_SH_N / 64) + i) + 0.5;
        float y  = 1.0 - 2.0 * n / float(SKY_SH_N);
        float r  = sqrt(max(1.0 - y * y, 0.0));
        float a  = n * 2.39996323;
        vec3  d  = vec3(r * cos(a), y, r * sin(a));
        float b[9];
        shBasis(d, b);
        if (y > 0.0) {
            vec3 L = atmSkyFinish(atmSky(colortex15, res, d, sunTrue), d, sunTrue, -sunTrue);
            for (int k = 0; k < 9; k++) up[k] += L * b[k];
            cosSum += L * y;
        } else {
            for (int k = 0; k < 9; k++) lo[k] += b[k];   // ground added below
        }
    }
    for (int k = 0; k < 9; k++) { shUp[id * 9u + uint(k)] = up[k]; shLow[id * 9u + uint(k)] = lo[k]; }
    shCos[id] = cosSum;
    barrier();

    if (id == 0u) {
        vec3  U[9]; float G[9];
        for (int k = 0; k < 9; k++) { U[k] = vec3(0.0); G[k] = 0.0; }
        vec3 C = vec3(0.0);
        for (uint t = 0u; t < 64u; t++) {
            for (int k = 0; k < 9; k++) { U[k] += shUp[t * 9u + uint(k)]; G[k] += shLow[t * 9u + uint(k)]; }
            C += shCos[t];
        }
        float w = 4.0 * 3.14159265 / float(SKY_SH_N);
        // the ground, an even grey-brown glow
        vec3 skyIrrUp = C * w;   // irradiance on flat ground
        vec3 sunIrr   = atmSunColor(colortex14, res, sunTrue) * max(sunTrue.y, 0.0);
        // ground bounce kept dim, the bounce light handles the rest
        vec3 ground   = 0.2 * vec3(1.0, 0.95, 0.85) * (skyIrrUp + sunIrr * 0.15) / 3.14159265;
        // radiance SH to irradiance SH
        const float A[9] = float[9](3.141593, 2.094395, 2.094395, 2.094395, 0.785398, 0.785398, 0.785398, 0.785398, 0.785398);
        vec3 E[9];
        for (int k = 0; k < 9; k++) {
            vec3 Lk = (U[k] + ground * G[k]) * w;
            E[k] = Lk * A[k];
            if (any(isnan(E[k])) || any(isinf(E[k]))) E[k] = vec3(0.0);
        }
        // surface facing up, texel 21
        vec3 eUp = max(E[0] * 0.282095 + E[1] * 0.488603, vec3(0.0));   // same terms deferred reads
        for (int k = 0; k < 9; k++)
            imageStore(am_img, ivec2(12 + k, 0), vec4(E[k], k == 0 ? dot(eUp, vec3(0.2126, 0.7152, 0.0722)) : 1.0));
    }
#endif
}
