// Volumetric Fog //
// half res march in composite.csh, resolve in composite1.csh, upsample and apply in composite3
// underwater shafts read the raw march in composite
//
// near steps use the shadow map and cloud shadows, far steps out to the terrain only the cloud shadows
// terrain rays get full in-scatter and transmittance, sky rays only the mist and the light shadows take out

#define volFogEndRay 128.0   // underwater shafts only

#define volFogNearSteps (volumetricFogQuality * 3 / 2)   // 12 at the default 8
#define volFogFarSteps  (4 + volumetricFogQuality / 2)
#ifndef rainShaftDensity
#define rainShaftDensity 1.0
#endif

#ifndef fogMistFar
#define fogMistFar 0.7
#endif
#ifndef cloudRayStrength
#define cloudRayStrength 1.0
#endif
#ifndef cloudRayShadow
#define cloudRayShadow 0.8
#endif

// fog resolution, the images stay half size and low res only uses the top left part
// with render scale the grid only covers the rendered region
#ifdef RENDER_SCALED
ivec2 volFogSize() { return ivec2(ceil(rsSize * volFogScale)); }
// buffer pixel a fog texel stands for
ivec2 volFogSrc(ivec2 lp) {
    return min(ivec2((vec2(lp) + 0.5) / volFogScale), ivec2(rsSize) - 1);
}
#else
ivec2 volFogSize() { return ivec2(ceil(vec2(viewWidth, viewHeight) * volFogScale)); }
// full res pixel a fog texel stands for
ivec2 volFogSrc(ivec2 lp) {
    return min(ivec2((vec2(lp) + 0.5) / volFogScale), ivec2(viewWidth, viewHeight) - 1);
}
#endif

// View depth of a full-res pixel, vanilla or DH
// uses the real projection matrices, the old near/far version caused a harsh line at the DH border
float volFogViewZ(ivec2 px) {
    vec2  uv = rsToScreen((vec2(px) + 0.5) / vec2(viewWidth, viewHeight));   // screen uv for the projection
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

// Underwater Shafts //

float volFogCaustic(vec3 worldPos) {
    vec3 pos = worldPos + cameraPosition;
    float c = dot(getWaveHeight(pos.xz - pos.y, 1.0, 0.0, 0.0).xyz * 2.0 - 1.0, vec3(1.0));
    c = clamp(c * 0.1 + 0.9, 0.0, 1.0);
    c = pow(c, 8.0) * 14.0;
    return c * 0.5 + 0.5;
}

// returns (sun shafts, transmittance)
vec2 volFogMarchWater(vec2 uv, float sceneDepthLinear, float dither) {
    if (transitionFade * (1.0 - rainStrength) <= 0.0) return vec2(0.0, 1.0);

    float increment = 64.0 / volumetricFogQuality;
          increment *= (1.0 + rainStrength * 1.6);
    float startRay = 1.0 + dither * increment;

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
        float density = max(exp(-max(altBlocks - FogAltitude, 0.0) / 24.0), 0.05);

        #ifdef realCloudShadows
        if (sunVis > 0.0) sunVis *= vcCloudShadow(wp + cameraPosition, sunDirW, 2);
        #endif

        if (sunVis > 0.0) {
            float distToSurface = abs(wp.y - worldB.y) / max(abs(lightDir.y), 1e-3);
            vec3 cp = wp + lightDir * distToSurface; cp.y = worldB.y;
            float caus = volFogCaustic(cp);
            caus *= 0.5 + 0.5 * max(0.0, dot(normalize(wp - cameraPosition), lightDir));
            sunVis *= caus;
        }

        float sigmaS = 0.030 * density * FogStrength;
        float stepTr = exp(-sigmaS * stepWorld);
        float integ  = (1.0 - stepTr) / max(sigmaS, 1e-5);

        shafts   += transmit * (sunVis * phaseSun * sigmaS) * integ;
        transmit *= stepTr;

        if (transmit < 0.01) break;
    }

    return vec2(shafts, transmit);
}

// Air //

float volFogCloudBase() {
    #ifdef realCloudShadows
    return vcBase;   // set in vcWxInit()
    #else
    return 300.0 + float(cloudAltitude);
    #endif
}

// sun/moon visibility at a camera relative world position
float volFogLightVis(vec3 wp, vec4 shadowPos, bool useShadowMap) {
    float vis = 1.0;
    #ifdef shadowMap
    if (useShadowMap) {
        vec4 sc = shadowPos;
        sc.xy *= volFogDistort(sc.xy);
        sc.z  /= 6.0;
        vec3 c = sc.xyz * 0.5 + 0.5;
        c.z -= 0.0005;
        if (all(greaterThan(c.xy, vec2(0.0))) && all(lessThan(c.xy, vec2(1.0)))) {
            vis = shadow2D(shadowtex1, c).r;
        }
    }
    #endif
    #if defined realCloudShadows && defined cloudRays
    if (vis > 0.0) vis *= mix(1.0, vcCloudShadow(wp + cameraPosition, amLightDir, 1), cloudRayShadow);
    #endif
    return vis;
}

// Distant Showers //
// rain curtains under the heavy cloud cores, read from the cloud coverage map so they drift with their clouds
#if defined realCloudShadows && defined rainShafts
void volFogShowerSetup() {}   // amounts are set in vcWxInit()

float vfShowerWx = 0.0;   // rain band at the last shower found, for its colour
float volFogShowerAt(vec3 wpAbs, float horizDist) {
    if (vcShowerRainAmt + vcShowerClearAmt <= 0.0 || wpAbs.y > vcBase) return 0.0;
    // close ones look like smoke, fade them in with distance
    float nearFade = smoothstep(1000.0, 2400.0, horizDist);
    if (nearFade <= 0.0) return 0.0;

    float tw   = amWindOff / max(cloudWindSpeed, 1e-3);   // time, sped up by the gusts
    float fall = max(vcBase - wpAbs.y, 0.0);   // how far the rain has fallen
    float span = max(vcBase - amSeaLevel, 1.0);
    float f01  = clamp(fall / span, 0.0, 1.0);

    // rain slants with the wind and more on the way down, plus a little sway
    vec2 windDir = vcWindDir;
    vec2 xz = wpAbs.xz - windDir * fall * (0.30 * vcGust) * (0.4 + 1.2 * f01);
    // plain sines, this runs for every fog sample
    vec2 sway = 0.5 * vec2(sin(wpAbs.x / 430.0 + wpAbs.z / 610.0 + fall / 110.0 + 3.1),
                           sin(wpAbs.z / 470.0 - wpAbs.x / 650.0 + fall / 120.0 + 7.7));
    xz += sway * (110.0 * f01);   // none at the cloud base

    vec2 uv = (xz - vcMapOrigin()) / (cloudMapRes * cloudMapTexel);
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) return 0.0;
    vec2 cm = textureLod(cloudCovSampler, uv, 0.0).rg;
    if (cm.r <= 0.55) return 0.0;   // too thin for a shower core, skips the rest

    float wxLocal   = vcWxAt(xz);   // rain showers only in the weather band
    vfShowerWx = wxLocal;
    float core = vcShowerCore(cm, wxLocal);   // shared with the clouds
    if (core <= 0.0) return 0.0;
    // spreads out as it falls
    core = pow(min(core, 1.0), mix(1.0, 0.55, f01)) * max(core, 1.0);

    // heavier bursts of rain falling out of the cloud
    float packet = amValue2(vec2((xz.x + xz.y * 0.6) / 55.0, (wpAbs.y + tw * 7.0) / 95.0) + 11.3);
    packet = 0.55 + 1.2 * packet * packet;
    // vertical streaks with gaps
    float streak = amValue2(xz / 34.0 + 5.1);
    streak = 0.6 + 1.0 * streak * streak;

    // ragged top under the cloud base
    float top = smoothstep(vcBase, vcBase - 60.0 - 60.0 * amValue2(xz / 120.0 + 1.7), wpAbs.y);
    // virga on dry days, real rain reaches the ground
    float dry    = 1.0 - wxLocal;
    // only some showers, only the lowest part
    float virga  = dry * smoothstep(0.45, 0.75, amValue2(xz / 400.0 + 9.3));
    float endY   = amSeaLevel + virga * span * 0.25;
    float bottom = smoothstep(endY, endY + max(virga * 0.2 * span, 1.0), wpAbs.y) * (1.0 - 0.2 * f01);
    // band rain is a thin veil, fading out with distance
    float bandVeil = mix(1.0, 0.4 * smoothstep(20000.0, 8000.0, horizDist), wxLocal);
    return 0.0110 * rainShaftDensity * core * packet * streak * top * bottom * nearFade * bandVeil;
}
#endif

// one step of the integral, energy conserving (Hillaire 2015)
// T = mist (everything on terrain rays), Tair = air, sky rays only
// dens = average density over the step, x < 0 samples at the point
// wpB = second sample point in far steps, pass wp twice for one sample
void volFogAccum(vec3 wp, vec3 wpB, float dt, float vis, bool skyRay, float detail, vec3 dens,
                 inout vec3 S, inout vec3 T, inout vec3 Tair, inout vec2 skyShade) {
    bool twoPts = any(notEqual(wp, wpB));
    float y = wp.y + cameraPosition.y;
    if (dens.x < 0.0) dens = vec3(amAirDensity(y), amHazeDensity(y), amMistDensity(y));

    vec3  sR = vec3(0.0);
    float sM = 0.0;
    #ifdef atmosphereFog
    sR = amSigmaR * dens.x;
    sM = amSigmaM * dens.y;
    #endif

    float sF = amSigmaMist * dens.z;
    #ifdef fogMistNoise
    if (sF > amSigmaMist * 0.03) {
        vec2 xzAbs = wp.xz + cameraPosition.xz;
        // fog banks, in rain the land fills in
        float regionRaw = amMistRegion(xzAbs);
        if (twoPts) regionRaw = 0.5 * (regionRaw + amMistRegion(wpB.xz + cameraPosition.xz));
        float region = mix(regionRaw, 1.0, max(clamp(wxRain, 0.0, 1.0) * 0.6, clamp(amSnow, 0.0, 1.0) * 0.9));   // snow fills everything
        region = mix(region, max(region, 1.0), 0.6 * clamp(amHumid, 0.0, 1.0));   // humid land fills in
        // far away the gaps fill in and the mist thickens a little
        float far = smoothstep(1000.0, 4000.0, length(wp.xz)) * fogMistFar;
        region = mix(region, max(region, 1.3), far);
        sF *= region;
        if (detail > 0.0) sF *= amMistNoise(xzAbs);
    }
    #endif

    float sScat = sF;

    vec3 sigAir = amAirExt(sR, sM);
    vec3 sigF   = vec3(sF);
    vec3 sig    = sigAir + sigF;
    vec3 stepI  = dt * amExpInteg(sig * dt);
    vec3 integ  = (T * Tair) * stepI;
    // sky rays, the sky colour already holds the air so only the mist dims it
    vec3 integMist = skyRay ? T * (dt * amExpInteg(sigF * dt)) : integ;

    S += amSourceMist(sScat, vis) * integMist;

    #if defined realCloudShadows && defined rainShafts
    {
        // Showers, seen through the air like their clouds and coloured like the sky there
        float sRain = volFogShowerAt(wp + cameraPosition, length(wp.xz));
        if (twoPts) sRain = 0.5 * (sRain + volFogShowerAt(wpB + cameraPosition, length(wpB.xz)));
        if (sRain > 0.0) {
            const vec3 lw = vec3(0.2126, 0.7152, 0.0722);
            float airVis = skyRay ? dot(Tair, lw) : 1.0;
            float op     = (1.0 - exp(-sRain * dt)) * airVis;
            // a little darker than the sky behind, mist light without Atmosphere Fog
            vec3 skyCol  = (amSkyLum > 0.0) ? amSkyHue * amSkyLum : vec3(dot(amSourceMist(1.0, 1.0), lw));
            vec3 rainCol = skyCol * mix(0.68 + 0.22 * vis, 0.95, clamp(amSnow, 0.0, 1.0));   // snow showers are whiter
            // band rain is a bit greyer
            rainCol = mix(rainCol, mix(rainCol, vec3(dot(rainCol, lw)), 0.3), vfShowerWx);
            rainCol *= rainShaftBrightness;
            S += (skyRay ? T : T * Tair) * op * rainCol;
            T *= 1.0 - op;
        }
    }
    #endif
    vec3 src = vec3(0.0);
    if (skyRay) {
        // how much light the shadows take out of the sky's air, the sky gets darkened by it later
        const vec3 lw = vec3(0.2126, 0.7152, 0.0722);
        float lit  = dot(amSourceAir(sR, sM, vis, amSkyGate) * integ, lw);
        float full = dot(amSourceAir(sR, sM, 1.0, amSkyGate) * integ, lw);
        skyShade += vec2(lit, full);
    } else {
        src += amSourceAir(sR, sM, vis, amSkyGate);
    }

    S += src * integ;
    Tair *= exp(-sigAir * dt);
    T    *= exp(-sigF   * dt);
}

// uv of the full res pixel, sceneZ its view depth (1e6 = sky), S in-scatter, T transmittance
// skyDim = how much the shadowed air dims the sky behind the clouds, sky rays only
void volFogMarchAir(vec2 uv, float sceneZ, float dither, out vec3 S, out vec3 T, out float skyDim) {
    S = vec3(0.0);
    T = vec3(1.0);
    skyDim = 1.0;
    vec3 Tair = vec3(1.0);
    vec2 skyShade = vec2(0.0);   // sky rays: lit, unshadowed air light

    bool skyRay = sceneZ >= 1e5;
    #ifdef realCloudShadows
    // the sky behind a band is already grey, leave the band's shade out of sky rays
    vcBandSunMix = skyRay ? 0.0 : 1.0;
    #endif

    vec4 vFar  = gbufferProjectionInverse * vec4(uv * 2.0 - 1.0, 1.0, 1.0);
    vec3 viewK = vFar.xyz / vFar.w;
    viewK /= -viewK.z;
    float lenK = length(viewK);
    vec3  dir  = mat3(gbufferModelViewInverse) * (viewK / lenK);
    vec3  orig = gbufferModelViewInverse[3].xyz;
    float camY = cameraPosition.y + orig.y;

    amRaySetup(colortex15, vec2(viewWidth, viewHeight), dir);
    #if defined realCloudShadows && defined rainShafts
    volFogShowerSetup();
    #endif

    float tEnd;
    if (skyRay) {
        tEnd = amSkyMaxDist * 2.0;   // far enough for showers on the horizon
        float base = volFogCloudBase();
        if (camY < base && dir.y > 0.0) tEnd = min(tEnd, (base - camY) / dir.y);
    } else {
        tEnd = sceneZ * lenK;
    }

    mat4 shadowMat = shadowProjection * shadowModelView;
    vec4 shA = shadowMat * vec4(orig, 1.0);
    vec4 shB = shadowMat * vec4(dir, 0.0);

    // fixed step boundaries from the camera so the samples don't move, stretched steps drew rings

    // Near, inside the shadow map, quadratic spacing
    float tNmax = max(float(shadowDistance) * 0.9, 16.0);
    float tN    = min(tEnd, tNmax);
    int   N1    = skyRay ? max(3, volFogNearSteps / 3) : max(3, volFogNearSteps);
    float ta    = 0.0;
    for (int i = 0; i < N1; i++) {
        if (ta >= tN) break;   // short rays only use the first few steps
        float xb  = float(i + 1) / float(N1);
        float tbF = tNmax * xb * xb;
        float tb  = min(tbF, tN);
        float ts  = mix(ta, tb, dither);
        float dt  = tb - ta;

        vec3  wp  = orig + dir * ts;
        float vis = volFogLightVis(wp, shA + shB * ts, true);
        // layers are integrated exactly, only shadows and noise are sampled
        vec3 dens = vec3(amExpColumn(camY + dir.y * ta, dir.y, dt, amSeaLevel, amAirHeight),
                         amExpColumn(camY + dir.y * ta, dir.y, dt, amSeaLevel, amHazeHeight),
                         amExpColumn(camY + dir.y * ta, dir.y, dt, amSeaLevel, amMistH)) / max(dt, 1e-3);
        volFogAccum(wp, wp, dt, vis, skyRay, 1.0, dens, S, T, Tair, skyShade);
        ta = tb;
    }

    // Far, out to the terrain or cloud base, exponential spacing
    if (tEnd > tN + 1.0) {
        float tFar  = max(amSkyMaxDist * 2.0, tNmax * 2.0);
        int   N2    = skyRay ? min(6, volFogFarSteps) : volFogFarSteps;
        float ratio = tFar / tNmax;
        ta = tNmax;
        for (int i = 0; i < N2; i++) {
            if (ta >= tEnd) break;
            float tbF = (i == N2 - 1) ? max(tFar, tEnd) : tNmax * pow(ratio, float(i + 1) / float(N2));
            float tb  = min(tbF, tEnd);
            // one random point in each half of the step for fog banks and showers
            float ts  = mix(ta, tb, dither * 0.5);
            float tsB = mix(ta, tb, 0.5 + dither * 0.5);
            float dt  = tb - ta;

            vec3  wp  = orig + dir * ts;
            vec3  wpB = orig + dir * tsB;
            float vis = volFogLightVis(orig + dir * mix(ts, tsB, 0.5), vec4(0.0), false);
            // layers integrated exactly over the long far steps
            vec3 dens = vec3(amExpColumn(camY + dir.y * ta, dir.y, dt, amSeaLevel, amAirHeight),
                             amExpColumn(camY + dir.y * ta, dir.y, dt, amSeaLevel, amHazeHeight),
                             amExpColumn(camY + dir.y * ta, dir.y, dt, amSeaLevel, amMistH)) / max(dt, 1e-3);
            // fine noise only on steps that start close
            volFogAccum(wp, wpB, dt, vis, skyRay, (ta < 512.0) ? 1.0 : 0.0, dens, S, T, Tair, skyShade);
            ta = tb;

            if (max(max(T.r, T.g), T.b) * max(max(Tair.r, Tair.g), Tair.b) < 0.002) break;
        }
    }

    if (!skyRay) {
        T *= Tair;
    } else if (skyShade.y > 1e-6) {
        // sky dims by the share of light the shadowed air takes out, grey so no colour shift
        float blocked = max(skyShade.y - skyShade.x, 0.0) / max(max(amSkyLum, skyShade.y), 1e-6);
        // faded near the horizon, the sky's light there comes from far past this march
        blocked *= smoothstep(0.0, 0.06, dir.y);
        // kept apart from T, composite3 only dims the sky behind the clouds
        skyDim = clamp(1.0 - blocked * cloudRayStrength, 0.5, 1.0);
    }
}
#endif

// Upsample //
// rgb = in-scatter, a = view depth (history only), transmittance in the second texture
#ifdef VOLFOG_COMPOSITE
    // composite runs before the resolve, read this frame's raw march
    #define VOLFOG_UPSAMPLE
    uniform sampler2D fogSampler;
    uniform sampler2D fogTSampler;
#elif defined VOLFOG_UPSAMPLE
    // resolve alternates between two image pairs, each frame's result is the next frame's history
    uniform sampler2D fogOutSampler;
    uniform sampler2D fogOutTSampler;
    uniform sampler2D fogHistSampler;
    uniform sampler2D fogHistTSampler;
#endif
#ifdef VOLFOG_COMPOSITE
    #define volFogTexS(t) texelFetch(fogSampler,  t, 0)
    #define volFogTexT(t) texelFetch(fogTSampler, t, 0)
#elif defined VOLFOG_UPSAMPLE
    #define volFogTexS(t) (((frameCounter & 1) == 0) ? texelFetch(fogOutSampler,  t, 0) : texelFetch(fogHistSampler,  t, 0))
    #define volFogTexT(t) (((frameCounter & 1) == 0) ? texelFetch(fogOutTSampler, t, 0) : texelFetch(fogHistTSampler, t, 0))
#endif
#ifdef VOLFOG_UPSAMPLE

void volFogFetch(vec2 fragCoord, out vec4 scat, out vec4 trans) {
    ivec2 lowSize = volFogSize();
    ivec2 fullMax = ivec2(viewWidth, viewHeight) - 1;
    float linZ    = volFogViewZ(ivec2(fragCoord));
    #ifndef VOLFOG_COMPOSITE
    linZ = (linZ >= 1e5) ? 60000.0 : min(linZ, 54000.0);   // same encoding as the stored depth
    #endif

    vec2  f  = fragCoord * volFogScale - 0.5;
    ivec2 b  = ivec2(floor(f));
    vec2  fw = f - vec2(b);

    vec4  sumS = vec4(0.0), sumT = vec4(0.0);
    float wSum = 0.0;
    vec4  bestS = vec4(0.0), bestT = vec4(1.0);
    float bestErr = 1e9;
    float zMin = 1e9, zMax = 0.0;

    for (int i = 0; i < 4; i++) {
        ivec2 o  = ivec2(i & 1, i >> 1);
        ivec2 t  = clamp(b + o, ivec2(0), lowSize - 1);
        vec4  s  = volFogTexS(t);
        #ifdef VOLFOG_COMPOSITE
        float tz = volFogViewZ(volFogSrc(t));
        #else
        float tz = s.a;   // stored by the resolve, sky = 60000
        #endif
        vec4  tr = volFogTexT(t);

        float err = abs(tz - linZ) / max(linZ, 0.1);
        float wb  = (o.x == 1 ? fw.x : 1.0 - fw.x) * (o.y == 1 ? fw.y : 1.0 - fw.y);
        float w   = (wb + 0.02) / (0.02 + err);   // a matching texel counts even at the far corner

        sumS += s * w;
        sumT += tr * w;
        wSum += w;
        if (err < bestErr) { bestErr = err; bestS = s; bestT = tr; }
        zMin = min(zMin, tz); zMax = max(zMax, tz);
    }

    // thin silhouettes against the sky miss all four low res texels, look one ring further out
    // only when this pixel is nearer or farther than all four
    bool outside = linZ < zMin * 0.9 || linZ > zMax * 1.1;
    if (bestErr > 0.15 && outside) {
        vec4  rS = vec4(0.0), rT = vec4(0.0);
        float rW = 0.0;
        // the 8 texels around the 2x2, second texture only at the right depth
        const ivec2 ring[8] = ivec2[8](ivec2(-1, 0), ivec2(-1, 1), ivec2(2, 0), ivec2(2, 1),
                                       ivec2(0, -1), ivec2(1, -1), ivec2(0, 2), ivec2(1, 2));
        for (int j = 0; j < 8; j++) {
            ivec2 o = ring[j];
            ivec2 t = clamp(b + o, ivec2(0), lowSize - 1);
            vec4  s = volFogTexS(t);
            #ifdef VOLFOG_COMPOSITE
            float tz = volFogViewZ(volFogSrc(t));
            #else
            float tz = s.a;
            #endif
            float err = abs(tz - linZ) / max(linZ, 0.1);
            if (err > 0.15) continue;
            vec2  d = vec2(o) - fw;   // offset in low res texels
            float w = 1.0 / ((0.02 + err) * (1.0 + dot(d, d)));
            rS += s * w;
            rT += volFogTexT(t) * w;
            rW += w;
        }
        // only if the ring found a closer depth
        if (rW > 0.0 && bestErr > 0.15) { scat = rS / rW; trans = rT / rW; return; }
    }

    if (wSum > 1e-4) { scat = sumS / wSum; trans = sumT / wSum; }
    else             { scat = bestS;       trans = bestT; }
}
#endif

// underwater shafts, composite.fsh
#ifdef VOLFOG_COMPOSITE
vec3 applyVolFogWater(vec3 color, vec3 sunLightCol) {
    vec4 s, t;
    volFogFetch(gl_FragCoord.xy, s, t);
    vec3 sunLight = sunLightCol * vec3(0.55, 0.72, 0.9);
    vec3 shafts = sunLight * s.r * (shaftStrength * transitionFade * (1.0 - rainStrength));
    return max(color + shafts, vec3(0.0));
}
#endif
