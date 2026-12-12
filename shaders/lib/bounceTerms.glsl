// Bounce Light Terms //
// worked out in composite.csh at fog resolution, smoothed over frames
// bounce colour from the sunlit blocks around, how much reaches the face, how much sky is covered
// rgba32f: rg = bounce colour (luminance 1), b = received / 2 and covered, a = view depth (< 0 = nothing)
#ifndef BOUNCE_TERMS_INCLUDED
#define BOUNCE_TERMS_INCLUDED

// covers the rendered region only with render scale
#ifdef RENDER_SCALED
ivec2 bncSize() { return ivec2(ceil(rsSize * volFogScale)); }
#else
ivec2 bncSize() { return ivec2(ceil(vec2(viewWidth, viewHeight) * volFogScale)); }
#endif

// received and covered packed as a whole number, 10 bits each
vec4 bncPack(vec3 flux, float received, float covered, float z) {
    float a = floor(clamp(received * 0.5, 0.0, 1.0) * 1023.0 + 0.5);
    float b = floor(clamp(covered, 0.0, 1.0) * 1023.0 + 0.5);
    return vec4(flux.rg, a * 1024.0 + b, z);
}
void bncUnpack(vec4 v, out vec3 flux, out float received, out float covered) {
    flux = vec3(v.rg, (1.0 - 0.2126 * v.r - 0.7152 * v.g) / 0.0722);
    flux = max(flux, vec3(0.0));
    float a = floor(v.b / 1024.0 + 0.0005);
    float b = v.b - a * 1024.0;
    received = clamp(a / 1023.0, 0.0, 1.0) * 2.0; covered = clamp(b / 1023.0, 0.0, 1.0);
}

#ifdef BNC_COMPUTE
float bncDistort(vec2 pos) { return 1.0 / ((1.0 - shadowDistortion) + length(pos) * shadowDistortion); }

void bncCompute(ivec2 lp) {
    #ifdef RENDER_SCALED
    ivec2 src = min(ivec2((vec2(lp) + 0.5) / volFogScale), ivec2(rsSize) - 1);
    #else
    ivec2 src = min(ivec2((vec2(lp) + 0.5) / volFogScale), ivec2(viewWidth, viewHeight) - 1);
    #endif
    vec2  uv  = rsToScreen((vec2(src) + 0.5) / vec2(viewWidth, viewHeight));   // screen uv
    float z   = texelFetch(depthtex1, src, 0).r;
    if (z >= 1.0 || z < 0.56) {   // sky, DH, hand
        imageStore(bncCur_img, lp, vec4(1.0, 1.0, 0.0, -1.0));
        return;
    }
    vec4 vp = gbufferProjectionInverse * vec4(vec3(uv, z) * 2.0 - 1.0, 1.0);
    vec3 viewPos  = vp.xyz / vp.w;
    vec3 worldPos = mat3(gbufferModelViewInverse) * viewPos + gbufferModelViewInverse[3].xyz;
    vec3 nW       = mat3(gbufferModelViewInverse) * normalize(decodeNormal(texelFetch(colortex1, src, 0).xy));
    float linZ    = -viewPos.z;

    const float R = bounceRadius;
    vec3  pW  = worldPos + nW * 0.75;   // just in front of the face
    vec3  pS  = (shadowModelView * vec4(pW, 1.0)).xyz;
    vec2  pc  = (shadowProjection * vec4(pS, 1.0)).xy;
    vec3  nS  = normalize(mat3(shadowModelView) * nW);
    float rClip = R * shadowProjection[0][0];
    vec3  cSum = vec3(0.0);
    float wSum = 0.0, gSum = 0.0, nCov = 0.0, nTaken = 0.0;
    bool  inMap = all(lessThan(abs(pc), vec2(0.97)));
    float rot = fract(float(frameCounter & 1023) * 0.618034
                    + fract(52.9829189 * fract(dot(vec2(lp), vec2(0.06711056, 0.00583715)))));
    // 4 a frame, radius and angle shift every frame, the history adds them up
    float rj = fract(rot * 7.31 + 0.5);
    for (int i = 0; i < 4; i++) {
        if (!inMap) break;
        float a  = (rot + float(i) * 0.618034) * 6.2831853;
        float u  = (float(i) + rj) / 4.0;
        vec2  q  = pc + vec2(cos(a), sin(a)) * sqrt(u) * rClip;
        vec2  qd = q * bncDistort(q) * 0.5 + 0.5;
        nTaken += 1.0;
        if (any(lessThan(qd, vec2(0.0))) || any(greaterThan(qd, vec2(1.0)))) continue;
        vec2  sc1 = textureLod(shadowcolor1, qd, 0.0).rg;
        vec3  vS  = (shadowProjectionInverse * vec4(q, (sc1.g * 2.0 - 1.0) * 6.0, 1.0)).xyz;
        nCov += step(2.0, vS.z - pS.z);   // sky covered here
        if (sc1.r > 0.5) continue;   // water
        float dist = length(vS - pS);
        float w    = 1.0 - (dist * dist) / (R * R);
        if (w <= 0.0) continue;
        vec3  dn  = (pS - vS) / max(dist, 1e-3);
        float g   = max(dn.z, 0.0) * max(dot(nS, -dn), 0.0) / (1.0 + dist * dist * 0.25);
        cSum += textureLod(shadowcolor0, qd, 0.0).rgb * w * (0.2 + 40.0 * g);
        wSum += w;
        gSum += w * g;
    }
    float lumC = dot(cSum, vec3(0.2126, 0.7152, 0.0722));
    vec3  flux = (wSum > 0.0 && lumC > 1e-5) ? mix(vec3(1.0), cSum / lumC, clamp(wSum * 12.0 / max(nTaken, 1.0), 0.0, 1.0)) : vec3(1.0);
    float received = clamp(gSum / (max(nTaken, 1.0) * 0.012), 0.0, 2.0);
    float covered  = inMap ? nCov / max(nTaken, 1.0) : 0.0;

    // previous frames, reprojected
    vec3 prevView = (gbufferPreviousModelView * vec4(worldPos + cameraPosition - previousCameraPosition, 1.0)).xyz;
    vec4 prevClip = gbufferPreviousProjection * vec4(prevView, 1.0);
    vec2 prevUV   = prevClip.xy / prevClip.w * 0.5 + 0.5;
    if (all(greaterThan(prevUV, vec2(0.0))) && all(lessThan(prevUV, vec2(1.0)))) {
        // blend the 4 history texels on the same surface
        ivec2 size = bncSize();
        vec2  hf   = prevUV * vec2(size) - 0.5;
        ivec2 hb   = ivec2(floor(hf));
        vec2  hw   = hf - vec2(hb);
        float expZ = -prevView.z;
        vec3  sF = vec3(0.0); float sR = 0.0, sC = 0.0, sW = 0.0;
        for (int k = 0; k < 4; k++) {
            ivec2 o = ivec2(k & 1, k >> 1);
            vec4  h = texelFetch(bncHistSampler, clamp(hb + o, ivec2(0), size - 1), 0);
            if (h.a <= 0.0 || abs(h.a - expZ) > 0.05 * expZ + 0.3 || any(isnan(h))) continue;
            float w = (o.x == 1 ? hw.x : 1.0 - hw.x) * (o.y == 1 ? hw.y : 1.0 - hw.y) + 1e-3;
            vec3 hf3; float hr, hc;
            bncUnpack(h, hf3, hr, hc);
            sF += hf3 * w; sR += hr * w; sC += hc * w; sW += w;
        }
        if (sW > 0.0) {
            sF /= sW; sR /= sW; sC /= sW;
            // ~12 frames when still, fewer while moving
            vec2  moved = (prevUV - uv) * vec2(viewWidth, viewHeight);
            float keep  = mix(0.92, 0.75, smoothstep(0.5, 8.0, length(moved)));
            flux     = mix(flux, sF, keep);
            received = mix(received, sR, keep);
            covered  = mix(covered, sC, keep);
        }
    }
    flux /= max(dot(flux, vec3(0.2126, 0.7152, 0.0722)), 1e-4);
    imageStore(bncCur_img, lp, bncPack(flux, received, covered, linZ));
}
#endif
#endif
