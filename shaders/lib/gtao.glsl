// GTAO //
// Jimenez et al. 2016, after XeGTAO, one slice per frame, TAA averages them
// needs dh.glsl, depthtex1, gbufferProjection(Inverse), viewWidth/Height, frameCounter
#ifndef GTAO_INCLUDED
#define GTAO_INCLUDED

// uv is buffer uv, reads clamp to the rendered region (clamp to edge), positions use the screen uv
vec3 gtaoViewPos(vec2 uv) {
    vec2  tuv = rsClampBuf(uv);
    vec2  suv = rsToScreen(uv);
    float z = texture2D(depthtex1, tuv).r;
    #ifdef DISTANT_HORIZONS
    if (z >= 1.0) {
        float dz = texture2D(dhDepthTex1, tuv).r;
        if (dz < 1.0) {
            vec4 vp = dhProjectionInverse * (vec4(suv, dz, 1.0) * 2.0 - 1.0);
            return vp.xyz / vp.w;
        }
        return vec3(0.0, 0.0, -1e6);
    }
    #endif
    vec4 vp = gbufferProjectionInverse * (vec4(suv, z, 1.0) * 2.0 - 1.0);
    return vp.xyz / vp.w;
}

float gtaoFastAcos(float x) {
    float ax = abs(x);
    float r  = (-0.156583 * ax + 1.570796) * sqrt(max(1.0 - ax, 0.0));
    return x >= 0.0 ? r : 3.141593 - r;
}

float gtaoSlice(vec2 uv, vec3 P, vec3 N, vec3 V, float R, float radiusPx, float phi, float n2) {
    vec2  dirS  = vec2(cos(phi), sin(phi));
    vec2  texel = 1.0 / vec2(viewWidth, viewHeight);
    // slice plane and the projected normal
    vec3  dirV    = vec3(dirS, 0.0);
    vec3  orthoV  = dirV - dot(dirV, V) * V;
    vec3  axisV   = normalize(cross(dirV, V));
    vec3  projN   = N - axisV * dot(N, axisV);
    float projLen = length(projN);
    if (projLen < 1e-4) return 1.0;
    float signN   = sign(dot(orthoV, projN));
    float cosN    = clamp(dot(projN, V) / projLen, 0.0, 1.0);
    float n       = signN * gtaoFastAcos(cosN);

    float lo0 = cos(n + 1.570796), lo1 = cos(n - 1.570796);
    float hc0 = lo0, hc1 = lo1;
    int   steps = max(aoQuality, 2);
    float falloffFrom = 0.4 * R, falloffRange = 0.6 * R;
    for (int i = 0; i < steps; i++) {
        float s   = (float(i) + n2) / float(steps);
        float off = s * s * radiusPx + 1.0;   // more samples close in
        vec2  o   = dirS * off * texel;

        vec3  d0 = gtaoViewPos(uv + o) - P;
        vec3  d1 = gtaoViewPos(uv - o) - P;
        float l0 = length(d0), l1 = length(d1);
        float w0 = clamp(1.0 - (l0 - falloffFrom) / falloffRange, 0.0, 1.0);
        float w1 = clamp(1.0 - (l1 - falloffFrom) / falloffRange, 0.0, 1.0);
        hc0 = max(hc0, mix(lo0, dot(d0, V) / max(l0, 1e-4), w0));
        hc1 = max(hc1, mix(lo1, dot(d1, V) / max(l1, 1e-4), w1));
    }

    float h0 = -gtaoFastAcos(hc1);
    float h1 =  gtaoFastAcos(hc0);
    h0 = n + clamp(h0 - n, -1.570796, 1.570796);
    h1 = n + clamp(h1 - n, -1.570796, 1.570796);
    float sinN = sin(n);
    float a0 = (cosN + 2.0 * h0 * sinN - cos(2.0 * h0 - n)) * 0.25;
    float a1 = (cosN + 2.0 * h1 * sinN - cos(2.0 * h1 - n)) * 0.25;
    // as a fraction of what this slice sees unblocked
    return clamp((a0 + a1) / max(cosN + n * sinN, 1e-3), 0.0, 1.0);
}

// P = view position, N = view normal
float gtao(vec2 uv, vec3 P, vec3 N, bool dh) {
    float dist = -P.z;
    if (dist <= 0.0) return 1.0;
    vec3 V = normalize(-P);

    // world radius, grows with distance
    float R = max(0.6 * aoRadius, dist * 0.012);
    if (dh) R = max(R, 4.0);
    // in rendered pixels, the step offsets below are rendered pixels too
    #ifdef RENDER_SCALED
    float renderHeight = rsSize.y;
    #else
    float renderHeight = viewHeight;
    #endif
    float pxPerUnit = gbufferProjection[1][1] * 0.5 * renderHeight / dist;
    float radiusPx  = min(R * pxPerUnit, 0.15 * renderHeight);
    if (radiusPx < 1.5) return 1.0;

    // slice noise, fixed on DH terrain with two crossed slices
    vec2  fc   = gl_FragCoord.xy + (dh ? 0.0 : 5.588238 * float(frameCounter & 63));
    float n1   = fract(52.9829189 * fract(dot(fc, vec2(0.06711056, 0.00583715))));
    float n2   = fract(n1 * 1.618034 + 0.31);
    float phi  = n1 * 3.141593;
    if (dh) return 0.5 * (gtaoSlice(uv, P, N, V, R, radiusPx, phi, n2) + gtaoSlice(uv, P, N, V, R, radiusPx, phi + 1.570796, n2));
    return gtaoSlice(uv, P, N, V, R, radiusPx, phi, n2);
}
#endif
