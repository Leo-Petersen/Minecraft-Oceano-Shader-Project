// Volumetric Fog Resolve //
// reprojects last frame's fog, clamps it to this frame's neighbourhood and blends
layout(local_size_x = 16, local_size_y = 16) in;
#include "/lib/settings.glsl"
#ifdef RENDER_SCALED
const vec2 workGroupsRender = vec2(RS_WG_FOG, RS_WG_FOG);
#else
const vec2 workGroupsRender = vec2(volFogScale, volFogScale);
#endif

uniform sampler2D depthtex0;
#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
uniform mat4 dhProjectionInverse;
#endif

uniform sampler2D fogSampler;   // this frame, raw
uniform sampler2D fogTSampler;
// last frame's resolved fog, the two image pairs swap every frame
uniform sampler2D fogHistSampler;
uniform sampler2D fogHistTSampler;
uniform sampler2D fogOutSampler;
uniform sampler2D fogOutTSampler;
uniform int frameCounter;

uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferPreviousModelView;
uniform mat4 gbufferPreviousProjection;

uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;

uniform float viewWidth;
uniform float viewHeight;
uniform int   isEyeInWater;

layout(rgba16f) writeonly uniform image2D fogOut_img;
layout(rgba16f) writeonly uniform image2D fogOutT_img;
layout(rgba16f) writeonly uniform image2D fogHist_img;
layout(rgba16f) writeonly uniform image2D fogHistT_img;
#define fogEven ((frameCounter & 1) == 0)

#include "/lib/volFog.glsl"

#define fogSkyZ 60000.0
#define fogHistoryWeight 0.90   // how much of last frame is kept

#if defined shadowMap && defined BounceLight && defined BounceRSM && defined bounceTemporal
// keeps this frame's bounce terms for deferred.fsh and the next frame
uniform sampler2D bncCurSampler;
layout(rgba32f) writeonly uniform image2D bncHist_img;
#define BNC_COPY
#endif

void main() {
#ifdef BNC_COPY
    {
        ivec2 blp = ivec2(gl_GlobalInvocationID.xy);
        #ifdef RENDER_SCALED
        ivec2 bncN = ivec2(ceil(rsSize * volFogScale));   // same as bncSize()
        #else
        ivec2 bncN = ivec2(ceil(vec2(viewWidth, viewHeight) * volFogScale));
        #endif
        if (all(lessThan(blp, bncN)))
            imageStore(bncHist_img, blp, texelFetch(bncCurSampler, blp, 0));
    }
#endif
#ifdef volumetricLight
    ivec2 lp   = ivec2(gl_GlobalInvocationID.xy);
    ivec2 size = volFogSize();
    if (any(greaterThanEqual(lp, size))) return;

    ivec2 fullMax = ivec2(viewWidth, viewHeight) - 1;
    ivec2 src     = volFogSrc(lp);
    float z       = volFogViewZ(src);
    bool  sky     = z >= 1e5;
    float zStore  = sky ? fogSkyZ : min(z, fogSkyZ * 0.9);

    vec4 curS = texelFetch(fogSampler,  lp, 0);
    vec4 curT = texelFetch(fogTSampler, lp, 0);

    #ifdef fogTemporal
    // neighbourhood of the fresh samples
    vec3 mnS = curS.rgb, mxS = curS.rgb;
    vec4 mnT = curT, mxT = curT;
    // plus-shaped, 4 neighbours
    const ivec2 nb[4] = ivec2[4](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1));
    // only neighbours on the same surface, all of them when there are too few (foliage)
    vec3  nbS = curS.rgb;
    vec4  nbT = curT;
    float nbN = 1.0;
    vec3 aMnS = curS.rgb, aMxS = curS.rgb;
    vec4 aMnT = curT,     aMxT = curT;
    for (int i = 0; i < 4; i++) {
        ivec2 q = clamp(lp + nb[i], ivec2(0), size - 1);
        vec4 s = texelFetch(fogSampler,  q, 0);
        vec4 t = texelFetch(fogTSampler, q, 0);
        aMnS = min(aMnS, s.rgb); aMxS = max(aMxS, s.rgb);
        aMnT = min(aMnT, t);     aMxT = max(aMxT, t);
        if (abs(s.a - zStore) > 0.15 * zStore + 1.0) continue;
        mnS = min(mnS, s.rgb); mxS = max(mxS, s.rgb);
        mnT = min(mnT, t); mxT = max(mxT, t);
        nbS += s.rgb; nbT += t; nbN += 1.0;
    }
    if (nbN < 2.5) { mnS = aMnS; mxS = aMxS; mnT = aMnT; mxT = aMxT; }
    nbS /= nbN; nbT /= nbN;
    // far pixels, wider clamp, more history
    float farF = sky ? 0.5 : smoothstep(500.0, 3000.0, z);
    vec3 padS = (mxS - mnS) * mix(0.25, 0.5, farF) + 1e-5;
    vec4 padT = (mxT - mnT) * mix(0.25, 0.5, farF) + 1e-4;

    // reproject the centre pixel
    vec2 uv   = rsToScreen((vec2(src) + 0.5) / vec2(viewWidth, viewHeight));   // screen uv
    vec4 vFar = gbufferProjectionInverse * vec4(uv * 2.0 - 1.0, 1.0, 1.0);
    vec3 viewK = vFar.xyz / vFar.w;
    viewK /= -viewK.z;

    vec3 prevView;
    if (sky) {
        // only rotation matters for the sky
        vec3 dirW = mat3(gbufferModelViewInverse) * normalize(viewK);
        prevView  = mat3(gbufferPreviousModelView) * dirW * 1000.0;
    } else {
        vec3 world = mat3(gbufferModelViewInverse) * (viewK * z) + gbufferModelViewInverse[3].xyz;
        prevView   = (gbufferPreviousModelView * vec4(world + cameraPosition - previousCameraPosition, 1.0)).xyz;
    }
    vec4 prevClip = gbufferPreviousProjection * vec4(prevView, 1.0);
    float prevZ   = sky ? fogSkyZ : -prevView.z;

    vec4  histS = vec4(0.0), histT = vec4(0.0);
    float wSum  = 0.0;
    if (prevClip.w > 0.0) {
        vec2 prevUV = prevClip.xy / prevClip.w * 0.5 + 0.5;
        if (all(greaterThan(prevUV, vec2(0.0))) && all(lessThan(prevUV, vec2(1.0)))) {
            vec2  hp = prevUV * vec2(size) - 0.5;
            ivec2 hb = ivec2(floor(hp));
            vec2  hf = hp - vec2(hb);
            for (int i = 0; i < 4; i++) {
                ivec2 o = ivec2(i & 1, i >> 1);
                ivec2 q = clamp(hb + o, ivec2(0), size - 1);
                vec4  s = fogEven ? texelFetch(fogHistSampler,  q, 0) : texelFetch(fogOutSampler,  q, 0);
                vec4  t = fogEven ? texelFetch(fogHistTSampler, q, 0) : texelFetch(fogOutTSampler, q, 0);
                // tap from another surface is thrown away
                float dz = abs(s.a - prevZ);
                float ok = (dz < 0.06 * prevZ + 0.75) ? 1.0 : 0.0;
                float w  = (o.x == 1 ? hf.x : 1.0 - hf.x) * (o.y == 1 ? hf.y : 1.0 - hf.y) * ok;
                histS += s * w; histT += t * w; wSum += w;
            }
        }
    }

    // no history, use the same-surface average
    float histOk = smoothstep(0.05, 0.6, wSum);
    vec3 outS = mix(nbS, curS.rgb, histOk);
    vec4 outT = mix(nbT, curT, histOk);
    if (wSum > 0.05) {
        histS /= wSum; histT /= wSum;
        bool bad = any(isnan(histS)) || any(isnan(histT)) || any(isinf(histS));
        if (!bad) {
            vec3 hS = clamp(histS.rgb, mnS - padS, mxS + padS);
            vec4 hT = clamp(histT, mnT - padT, mxT + padT);
            // partial footprints count less
            float keep = mix(fogHistoryWeight, 0.97, farF) * smoothstep(0.05, 0.6, wSum);
            outS = mix(outS, hS, keep);
            outT = mix(outT, hT, keep);
        }
    }
    #else
    vec3 outS = curS.rgb;
    vec4 outT = curT;
    #endif

    if (fogEven) {
        imageStore(fogOut_img,  lp, vec4(outS, zStore));
        imageStore(fogOutT_img, lp, clamp(outT, 0.0, 1.0));
    } else {
        imageStore(fogHist_img,  lp, vec4(outS, zStore));
        imageStore(fogHistT_img, lp, clamp(outT, 0.0, 1.0));
    }
#endif
}
