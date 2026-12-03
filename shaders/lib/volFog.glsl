// Volumetric sun shafts, marched at half res in composite.csh and upsampled in composite.fsh

#define volFogShaftDensity 0.030   // how much light the medium scatters per block
#define volFogHeightK      24.0    // vertical falloff of the shaft medium (blocks)
#define volFogFloor        0.05    // thin uniform term so high air still shafts
#define volFogEndRay       128.0

// View depth of a full-res pixel, vanilla or DH
// uses the real projection matrices, the old near/far version caused a harsh line at the DH border
float volFogViewZ(ivec2 px) {
    vec2  uv = (vec2(px) + 0.5) / vec2(viewWidth, viewHeight);
    float d  = texelFetch(depthtex0, px, 0).r;
    #ifdef DISTANT_HORIZONS
    if (d >= 1.0) {
        float dd = texelFetch(dhDepthTex0, px, 0).r;
        if (dd < 1.0) {
            vec4 v = dhProjectionInverse * vec4(vec3(uv, dd) * 2.0 - 1.0, 1.0);
            return -v.z / v.w;
        }
    }
    #endif
    if (d >= 1.0) return 1e6; // sky
    vec4 v = gbufferProjectionInverse * vec4(vec3(uv, d) * 2.0 - 1.0, 1.0);
    return -v.z / v.w;
}

#ifdef VOLFOG_MARCH

float volFogHG(float cosT, float g) {
    float g2 = g * g;
    return (1.0 - g2) / (4.0 * 3.14159265 * pow(max(1.0 + g2 - 2.0 * g * cosT, 1e-4), 1.5));
}

float volFogDistort(vec2 pos) {
    return 1.0 / ((1.0 - shadowDistortion) + length(pos) * shadowDistortion);
}

float volFogCaustic(vec3 worldPos) {
    vec3 pos = worldPos + cameraPosition;
    float c = dot(getWaveHeight(pos.xz - pos.y, 1.0, 0.0, 0.0).xyz * 2.0 - 1.0, vec3(1.0));
    c = clamp(c * 0.1 + 0.9, 0.0, 1.0);
    c = pow(c, 8.0) * 14.0;
    return c * 0.5 + 0.5;
}

// returns (sun shafts, transmittance)
vec2 volFogMarch(vec2 uv, float sceneDepthLinear, float dither) {
    // Everything gets multiplied by this later, so when it's zero the march is wasted work
    if (transitionFade * (1.0 - rainStrength) <= 0.0) return vec2(0.0, 1.0);

    float increment = 64.0 / volumetricFogQuality;
          increment *= (1.0 + rainStrength * 1.6);
    float startRay = 1.0 + dither * increment;

    // view ray, scaled to 1 block of view depth per unit
    vec4 vFar  = gbufferProjectionInverse * vec4(uv * 2.0 - 1.0, 1.0, 1.0);
    vec3 viewK = vFar.xyz / vFar.w;
    viewK /= -viewK.z;

    mat4 shadowMat = shadowProjection * shadowModelView * gbufferModelViewInverse;
    vec4 shadowA   = shadowMat * vec4(viewK, 0.0);
    vec4 shadowB   = shadowMat[3];

    vec3 worldA = mat3(gbufferModelViewInverse) * viewK;
    vec3 worldB = gbufferModelViewInverse[3].xyz;

    vec3 lightDir = normalize(mat3(gbufferModelViewInverse) * -shadowLightPosition);
    float stepWorld = increment * length(worldA);

    vec3  sunDirW  = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    float VoL      = clamp(dot(normalize(worldA), sunDirW), -1.0, 1.0);
    float gF       = clamp(shaftAnisotropy, 0.0, 0.95);
    float phaseSun = mix(volFogHG(VoL, -0.15), volFogHG(VoL, gF), 0.72);

    bool eyeWater = isEyeInWater > 0;

    float shafts   = 0.0;
    float transmit = 1.0;

    for (; startRay < volFogEndRay; startRay += increment) {
        if (startRay > sceneDepthLinear) break;

        vec4 shadowCoord = shadowA * startRay + shadowB;
        shadowCoord.xy *= volFogDistort(shadowCoord.xy);
        shadowCoord.z /= 6.0;
        vec3 sampleCoords = shadowCoord.xyz * 0.5 + 0.5;
        sampleCoords.z -= 0.0005;
        float sunVis = shadow2D(shadowtex1, sampleCoords).r;

        vec3 wp = worldA * startRay + worldB;
        float altBlocks = wp.y + eyeAltitude;
        float density = max(exp(-max(altBlocks - FogAltitude, 0.0) / volFogHeightK), volFogFloor);

        if (eyeWater && sunVis > 0.0) {
            float distToSurface = abs(wp.y - worldB.y) / max(abs(lightDir.y), 1e-3);
            vec3 cp = wp + lightDir * distToSurface; cp.y = worldB.y;
            float caus = volFogCaustic(cp);
            caus *= 0.5 + 0.5 * max(0.0, dot(normalize(wp - cameraPosition), lightDir));
            sunVis *= caus;
        }

        float sigmaS = volFogShaftDensity * density * FogStrength;
        float stepTr = exp(-sigmaS * stepWorld);
        float integ  = (1.0 - stepTr) / max(sigmaS, 1e-5);

        shafts   += transmit * (sunVis * phaseSun * sigmaS) * integ;
        transmit *= stepTr;

        if (transmit < 0.01) break; // nothing past here is visible
    }

    return vec2(shafts, transmit);
}
#endif

#ifdef VOLFOG_COMPOSITE
uniform sampler2D fogSampler;

vec2 volFogUpsample(vec2 fragCoord) {
    ivec2 lowSize = textureSize(fogSampler, 0);
    ivec2 fullMax = ivec2(viewWidth, viewHeight) - 1;
    float linZ    = volFogViewZ(ivec2(fragCoord));

    vec2  f  = fragCoord * 0.5 - 0.5;
    ivec2 b  = ivec2(floor(f));
    vec2  fw = f - vec2(b);

    vec2  sum  = vec2(0.0);
    float wSum = 0.0;
    vec2  best = vec2(0.0, 1.0);
    float bestErr = 1e9;

    for (int i = 0; i < 4; i++) {
        ivec2 o  = ivec2(i & 1, i >> 1);
        ivec2 t  = clamp(b + o, ivec2(0), lowSize - 1);
        float tz = volFogViewZ(min(t * 2 + 1, fullMax));
        vec2  s  = texelFetch(fogSampler, t, 0).rg;

        float err = abs(tz - linZ) / max(linZ, 0.1);
        float wb  = (o.x == 1 ? fw.x : 1.0 - fw.x) * (o.y == 1 ? fw.y : 1.0 - fw.y);
        float w   = wb / (0.02 + err);

        sum  += s * w;
        wSum += w;
        if (err < bestErr) { bestErr = err; best = s; }
    }

    return wSum > 1e-4 ? sum / wSum : best;
}

vec3 applyVolFog(vec3 color, vec3 sunLightCol) {
    vec2 fog = volFogUpsample(gl_FragCoord.xy);

    vec3 sunLight = sunLightCol;
    if (isEyeInWater > 0) sunLight *= vec3(0.55, 0.72, 0.9);

    vec3 shafts = sunLight * fog.r * (shaftStrength * transitionFade * (1.0 - rainStrength));
    return max(color + shafts, vec3(0.0));
}
#endif
