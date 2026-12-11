#include "/lib/wxRain.glsl"
// Atmosphere Medium //
// air = Rayleigh, same coefficients as the sky LUT, scaled up for Minecraft distances
// haze = aerosols (Mie), whitish horizon and the glow around the sun
// mist = low ground fog, thickest around sunrise and in rain, sits at Fog Altitude
// lit from the same LUTs as the sky so terrain, clouds and sky fade into the same air

#ifndef atmMediumIncluded
#define atmMediumIncluded

#define amSeaLevel    63.0
#define amAirHeight   700.0   // air scale height, blocks
#define amHazeHeight  180.0   // aerosol scale height, they hug the ground
#define amHazeAlbedo  0.90   // aerosols absorb a little
#define amMistBase    0.0016   // ground mist extinction per block at sea level, Fog Strength 0.25
#define amGroundAlb   0.15   // ground bounce into the fog
#define amSkyMaxDist  6000.0   // sky rays stop here or at the cloud base

#ifndef atmosApDensity
#define atmosApDensity 0.030
#endif
#ifndef fogHazeDensity
#define fogHazeDensity 1.0
#endif
#ifndef fogHorizonMatch
#define fogHorizonMatch 1.0
#endif
#ifndef fogMistMorning
#define fogMistMorning 1.0
#endif
#ifndef fogMistRain
#define fogMistRain 1.0
#endif
#ifndef fogMoonlight
#define fogMoonlight 1.0
#endif
#ifndef fogAfterRain
#define fogAfterRain 1.0
#endif
#ifndef biomeAirStrength
#define biomeAirStrength 1.0
#endif

// biome air, prepare5.csh
float amHumid = 0.0, amDry = 0.0, amCold = 0.0;
float amSnow = 0.0;   // snow falling
float amGust = 1.0;   // wind gusts
float amWindOff = 0.0;   // accumulated wind distance
vec2  amWind2 = vec2(0.0);   // accumulated 2D wind offset
#ifndef fogGusts
#define fogGusts 1.0
#endif
#ifndef fogSnow
#define fogSnow 1.0
#endif

#ifndef fogShaftContrast
#define fogShaftContrast 2.0
#endif
#ifndef fogAirSaturation
#define fogAirSaturation 0.5
#endif
#ifndef FogStrength
#define FogStrength 0.25
#endif
#ifndef FogAltitude
#define FogAltitude 85
#endif
#ifndef shaftAnisotropy
#define shaftAnisotropy 0.60
#endif

// real atmosphere is per km, a block is a metre, therefore Atmosphere Density 0.030 = 24x real air
#define amAirScale (atmosApDensity * 800.0)

// Per frame, set by amSetup() //
vec3  amSigmaR    = vec3(0.0);   // Rayleigh scattering at sea level, per block
float amSigmaM    = 0.0;   // aerosol scattering at sea level, per block
float amSigmaMBase = 0.0;   // same without biome and after-rain changes, for clouds
float amSigmaMist = 0.0;   // mist scattering below Fog Altitude, per block
float amMistH     = 11.0;   // mist scale height
vec3  amLightIrr  = vec3(0.0);   // shadow light irradiance, sky units
vec3  amAmbient   = vec3(0.0);   // isotropic sky light on the air
vec3  amAmbMist   = vec3(0.0);   // isotropic light on the mist
vec3  amLightDir  = vec3(0.0, 1.0, 0.0);
vec3  amSunDir    = vec3(0.0, 1.0, 0.0);
float amMieG      = 0.8;
vec3  amHazeTint  = vec3(1.0);   // aerosol colour, dust soaks up blue
float amSkyGate   = 1.0;   // 0 underground
float amTwGain    = 1.0;   // twilight sky gain

// Per ray, set by amRaySetup() //
float amPhR = 0.0, amPhM = 0.0, amPhF = 0.0;
vec3  amRatio = vec3(1.0);   // horizon match
float amSkyLum = 0.0;   // sky brightness above the horizon here
vec3  amRatioMist = vec3(1.0);   // horizon match for the mist
vec3  amSkyHue = vec3(1.0);   // sky colour above the horizon here, unit luminance
#define amMistMs 0.06   // multiple scattering inside the mist

float amHG(float c, float g) {
    float g2 = g * g;
    return (1.0 - g2) / (4.0 * 3.14159265 * pow(max(1.0 + g2 - 2.0 * g * c, 1e-4), 1.5));
}
// mist droplets, strong forward lobe
float amPhaseMist(float c) {
    float gF = clamp(shaftAnisotropy, 0.0, 0.95);
    return mix(amHG(c, -0.15), amHG(c, gF), 0.72);
}

// (1 - e^-x) / x, safe at 0
vec3 amExpInteg(vec3 x) {
    vec3 a = (1.0 - exp(-x)) / max(x, vec3(1e-6));
    vec3 b = 1.0 - 0.5 * x;
    return mix(a, b, vec3(lessThan(x, vec3(1e-3))));
}

// column of exp(-max(y - base, 0) / H) along a straight ray, closed form
float amExpColumn(float y0, float dy, float dist, float base, float H) {
    if (abs(dy) * dist < 1e-3 * H) return dist * exp(-max(y0 - base, 0.0) / H);
    float y1  = y0 + dy * dist;
    float lo  = min(y0, y1), hi = max(y0, y1);
    float ady = abs(dy);
    float flatLen = clamp(base - lo, 0.0, hi - lo) / ady;   // part below base, full density
    float a     = max(lo, base);
    float above = (hi > base) ? (H / ady) * (exp(-(a - base) / H) - exp(-(hi - base) / H)) : 0.0;
    return flatLen + above;
}

// air extinction, pulled toward grey by Air Saturation
vec3 amAirExt(vec3 sR, float sM) {
    vec3 e = sR + vec3(sM / amHazeAlbedo);
    float g = dot(e, vec3(0.2126, 0.7152, 0.0722));
    return mix(vec3(g), e, fogAirSaturation);
}

float amAirDensity(float y)  { return exp(-max(y - amSeaLevel, 0.0) / amAirHeight); }
float amHazeDensity(float y) { return exp(-max(y - amSeaLevel, 0.0) / amHazeHeight); }
// mist pools in low ground, densest at sea level
float amMistDensity(float y) { return exp(-max(y - amSeaLevel, 0.0) / amMistH); }

// smooth value noise, cubic so there are no grid diamonds
float amValue2(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return texture(noisetex, (i + f + 0.5) / 2048.0).r;
}

// fog banks, about 60% of the land is clear between them
float amMistRegion(vec2 xz) {
    vec2 drift = amWind2 * (0.6 / max(cloudWindSpeed, 1e-3));   // drifts with the wind
    float n = amValue2((xz + drift) / 900.0) * 0.65 + amValue2((xz - drift * 0.7) / 370.0 + 17.3) * 0.35;
    return smoothstep(0.55, 0.76, n) * 2.6;
}

// mist patches, two octaves drifting with the wind
#ifdef fogMistNoise
float amMistNoise(vec2 xz) {
    vec2 drift = amWind2 * (0.35 / max(cloudWindSpeed, 1e-3));   // drifts with the wind
    vec2 p1 = (xz + drift) / (56.0 * 2048.0);
    vec2 p2 = (xz - drift * 1.7) / (19.0 * 2048.0);
    float n = texture(noisetex, p1).r * 0.65 + texture(noisetex, p2 + 0.37).g * 0.35;
    // turbulent wisps, averages about 1
    return clamp((n - 0.5) * 3.5 + 1.0, 0.0, 2.0);
}
#endif

// Once per frame in prepare5.csh, results go to am_img
void amSetupCompute(sampler2D lutTex, sampler2D skyTex, vec2 res, vec3 sunDirTrue, vec3 lightDir, vec3 biome) {
    amSunDir   = sunDirTrue;
    amLightDir = lightDir;
    amSkyGate  = 1.0;

    float rain = clamp(wxRain, 0.0, 1.0);
    float sunY = sunDirTrue.y;
    float camAltKm = max(cameraPosition.y - amSeaLevel, 0.0) * 0.001;
    float rCam = atmosRg + 0.0005 + camAltKm;

    // Medium //
    amSigmaR = atmosRayS * 1e-3 * amAirScale;
    #ifdef biomeAtmosphere
    amHumid = biome.r * biomeAirStrength; amDry = biome.g * biomeAirStrength; amCold = biome.b * biomeAirStrength;
    #endif
    float dryC = clamp(amDry, 0.0, 1.0);

    // after the rain the ground steams and the dust is washed out
    float postRain = clamp(wetness - rainStrength, 0.0, 1.0) * fogAfterRain;   // instant rain, wetness lags

    amSigmaM = atmosMieS * 1e-3 * amAirScale * fogHazeDensity * (1.0 + 1.5 * rain + 0.8 * atmStorm);
    amSigmaMBase = amSigmaM;
    // humid air hazy, deserts dusty, cold air clean
    amSigmaM *= (1.0 + 0.8 * amHumid + 5.0 * amDry) * (1.0 - 0.7 * clamp(amCold, 0.0, 1.0)) * (1.0 - 0.6 * postRain);
    // dust is warm
    amHazeTint = mix(vec3(1.0), vec3(1.0, 0.72, 0.45), dryC);
    // falling snow, white and thick
    float snowC = clamp(amSnow, 0.0, 1.0);
    amSigmaM  *= 1.0 + 2.0 * snowC;
    amHazeTint = mix(amHazeTint, vec3(1.0), snowC);
    amMieG   = mix(atmosMieG, atmosRainG, rain);

    // mist, damp mornings and nights, rain soaks it
    float morning = time[0] + 0.55 * time[1];
    float mistTod = 0.25 + 1.6 * fogMistMorning * morning + 0.5 * time[5];
    mistTod += 0.9 * amHumid;   // jungles and swamps stay misty
    amSigmaMist = amMistBase * (float(FogStrength) / 0.25) * mistTod * (1.0 + 2.0 * fogMistRain * rain);
    amSigmaMist *= (1.0 + 1.5 * amHumid) * (1.0 - dryC) * (1.0 - 0.5 * clamp(amCold, 0.0, 1.0)) * (1.0 + 2.5 * postRain);
    amMistH     = mix(max(float(FogAltitude) - amSeaLevel, 6.0) * 0.5, 50.0, rain);   // rain fills the land more evenly
    amMistH    *= (1.0 + 0.5 * amHumid) * (1.0 + 0.4 * postRain);
    // snowfall fills the whole air
    amSigmaMist *= 1.0 + fogSnow * 3.0 * snowC;
    amMistH      = mix(amMistH, 90.0, snowC);

    // Light //
    // sun, scaled like the sky
    vec3  trSun   = atmFetchTrans(lutTex, res, rCam, clamp(sunY, -1.0, 1.0));
    float sunGate = smoothstep(-0.06, 0.02, sunY);
    vec3  sunIrr  = trSun * (atmosSkyBrightness * sunGate);
    // same white balance as the terrain sunlight
    {
        float l  = dot(sunIrr, vec3(0.2126, 0.7152, 0.0722));
        vec3  h  = (l > 1e-5) ? sunIrr / l : vec3(1.0);
        float mx = max(max(h.r, h.g), h.b), mn = min(min(h.r, h.g), h.b);
        float chroma = (mx > 1e-4) ? (mx - mn) / mx : 0.0;
        sunIrr = l * mix(h, vec3(1.0), chroma * 0.5);
    }

    // moon
    float moonUp  = 1.0 - smoothstep(-0.22, -0.08, sunY);
    vec3  moonIrr = vec3(0.10, 0.13, 0.20) * (moonUp * fogMoonlight);

    bool  lightIsSun = dot(lightDir, sunDirTrue) > 0.0;
    amLightIrr = (lightIsSun ? sunIrr : moonIrr) * lightSwapFade;
    amLightIrr *= (1.0 - rain * 0.97);

    // sky light from the multiple scattering LUT
    vec3 ms = atmFetchMS(lutTex, res, rCam, clamp(sunY, -1.0, 1.0)) * atmosSkyBrightness;
    // snow bounces more light
    float groundAlb = mix(amGroundAlb, 0.75, snowC);
    vec3 ground = sunIrr * (0.5 * groundAlb / 3.14159265 * max(sunY, 0.0)) * (1.0 - rain);
    amAmbient = ms + ground;

    // overcast
    float oa = smoothstep(0.0, 0.55, rain);
    vec3  rainAmb = atmosOvercastTint * atmOvercastLum(sunY) * mix(0.30, 0.42, snowC);   // snow brighter
    amAmbient = mix(amAmbient, rainAmb, oa);

    // night sky glow
    float night  = smoothstep(0.02, -0.10, sunY);
    float tintUp = smoothstep(0.0, 0.12, -sunY);
    amAmbient += (vec3(0.05, 0.09, 0.20) * 0.5 * tintUp + atmosApNightSky) * (night * (1.0 - rain * 0.9) * fogMoonlight);

    // mist lit by the whole sky, zenith + 4 at 24 degrees, ground below
    vec3 dome = atmSky(skyTex, res, vec3(0.0, 1.0, 0.0), sunDirTrue)
              + atmSky(skyTex, res, vec3( 0.917, 0.4,  0.0  ), sunDirTrue)
              + atmSky(skyTex, res, vec3(-0.917, 0.4,  0.0  ), sunDirTrue)
              + atmSky(skyTex, res, vec3( 0.0,   0.4,  0.917), sunDirTrue)
              + atmSky(skyTex, res, vec3( 0.0,   0.4, -0.917), sunDirTrue);
    amAmbMist = 0.5 * dome * 0.2 + ground;
    amAmbMist += (vec3(0.05, 0.09, 0.20) * 0.5 * tintUp + atmosApNightSky) * (night * (1.0 - rain * 0.9) * fogMoonlight);

    // match the twilight sky gain
    float tw = atmTwilightGain(sunY);
    amTwGain = tw;
    float gain = tw * (1.0 - 0.40 * atmStorm);
    amLightIrr *= gain;
    amAmbient  *= gain;
    amAmbMist  *= gain;
}

#ifdef AM_PREPARE
// texels 0-5 of am_img, texel 7 = biome easing
// writes am_img, declared by prepare5.csh
void amPack() {
    imageStore(am_img, ivec2(0, 0), vec4(amSigmaR, amSigmaM));
    imageStore(am_img, ivec2(1, 0), vec4(amLightIrr, amSigmaMist));
    imageStore(am_img, ivec2(2, 0), vec4(amAmbient, amMistH));
    imageStore(am_img, ivec2(3, 0), vec4(amAmbMist, amSigmaMBase));
    imageStore(am_img, ivec2(4, 0), vec4(amHazeTint, amMieG));
    imageStore(am_img, ivec2(5, 0), vec4(amHumid, amDry, amCold, amTwGain));
}
#else
#ifndef AM_SAMPLER_DECLARED
#define AM_SAMPLER_DECLARED
uniform sampler2D amSampler;   // am_img, written by prepare5.csh
#endif

// Per pixel, reads the per-frame state
void amSetup(sampler2D lutTex, sampler2D skyTex, vec2 res, vec3 sunDirTrue, vec3 lightDir, float skyGate) {
    amSunDir   = sunDirTrue;
    amLightDir = lightDir;
    amSkyGate  = skyGate;
    vec4 t0 = texelFetch(amSampler, ivec2(0, 0), 0);
    vec4 t1 = texelFetch(amSampler, ivec2(1, 0), 0);
    vec4 t2 = texelFetch(amSampler, ivec2(2, 0), 0);
    vec4 t3 = texelFetch(amSampler, ivec2(3, 0), 0);
    vec4 t4 = texelFetch(amSampler, ivec2(4, 0), 0);
    vec4 t5 = texelFetch(amSampler, ivec2(5, 0), 0);
    amSigmaR = t0.rgb;  amSigmaM = t0.a;
    amLightIrr = t1.rgb; amSigmaMist = t1.a * skyGate;
    amAmbient = t2.rgb;  amMistH = max(t2.a, 1.0);
    amAmbMist = t3.rgb;  amSigmaMBase = t3.a;
    amHazeTint = t4.rgb; amMieG = t4.a;
    amHumid = t5.r; amDry = t5.g; amCold = t5.b; amTwGain = max(t5.a, 1.0);
    vec4 t8 = texelFetch(amSampler, ivec2(8, 0), 0);
    amSnow = t8.r; amGust = max(t8.g, 0.5); amWindOff = t8.b;
    vec4 t9 = texelFetch(amSampler, ivec2(9, 0), 0);
    amWind2 = (dot(t9.zw, t9.zw) > 0.5) ? t9.xy : vec2(amWindOff, amWindOff * 0.3);
}
#endif

// Once per view ray, phase and horizon match
// far air fades into the sky behind it, brightness matched within [lo, hi], hue only part way
vec3 amMatch(vec3 target, vec3 model, float lo, float hi, float chroma, float amount) {
    const vec3 lw = vec3(0.2126, 0.7152, 0.0722);
    float lt = dot(target, lw), lm = dot(model, lw);
    if (lt <= 1e-7 || lm <= 1e-7) return vec3(1.0);
    float lr = clamp(lt / lm, lo, hi);
    vec3  hr = (target / lt) / max(model / lm, vec3(1e-4));
    hr = clamp(hr, vec3(0.6), vec3(1.6));
    hr = mix(vec3(1.0), hr, chroma);
    hr /= max(dot(hr * (model / lm), lw), 1e-4);   // unit luminance
    return mix(vec3(1.0), lr * hr, amount);
}

void amRaySetup(sampler2D skyTex, vec2 res, vec3 rd) {
    float cL = dot(rd, amLightDir);
    amPhR = atmPhaseR(cL);
    amPhM = atmPhaseM(cL, amMieG);
    amPhF = amPhaseMist(cL);

    amRatio  = vec3(1.0);
    amRatioMist = vec3(1.0);
    amSkyHue = vec3(1.0);
    amSkyLum = 0.0;
    #ifdef atmosphereFog
    {
        float y   = cameraPosition.y;
        vec3  sR  = amSigmaR * amAirDensity(y);
        float sM  = amSigmaM * amHazeDensity(y);
        vec3  sunK = amLightIrr * fogShaftContrast;
        vec3  num = sR * (amPhR * sunK + amAmbient) + sM * amHazeTint * (amPhM * sunK + amAmbient);
        vec3  den = amAirExt(sR, sM);
        vec3  sInf = num / max(den, vec3(1e-9));

        vec3 dirH = normalize(vec3(rd.x, max(rd.y, 0.02), rd.z));
        vec3 skyH = atmSky(skyTex, res, dirH, amSunDir);
        // twilight gain
        if (amTwGain > 1.0) skyH *= 1.0 + (amTwGain - 1.0) / (1.0 + dot(skyH, vec3(0.2126, 0.7152, 0.0722)));
        skyH += atmMoonSky(dirH, -amSunDir) * (smoothstep(0.02, -0.10, amSunDir.y) * (1.0 - wxRain * 0.95));
        skyH *= 1.0 - 0.40 * atmStorm;

        amSkyLum = dot(skyH, vec3(0.2126, 0.7152, 0.0722));
        amSkyHue = skyH / max(amSkyLum, 1e-5);

        // mist, 75% matched to the sky
        vec3 mInf = (amPhF + amMistMs) * amLightIrr + amAmbMist;
        amRatioMist = amMatch(skyH, mInf, 0.5, 2.0, 0.5, 0.75 * fogHorizonMatch);

        // dust keeps some of its colour
        amRatio = amMatch(skyH, sInf, 0.33, 3.0, 1.0, fogHorizonMatch * (1.0 - 0.6 * clamp(amDry, 0.0, 1.0)));
    }
    #endif
}

// source terms per unit length, unshadowed, vis = sun/moon visibility
vec3 amSourceAir(vec3 sR, float sM, float vis, float ambVis) {
    vec3 sunK = amLightIrr * (fogShaftContrast * vis);
    return amRatio * (sR * (amPhR * sunK + amAmbient * ambVis)
                    + sM * amHazeTint * (amPhM * sunK + amAmbient * ambVis));
}
vec3 amSourceMist(float sF, float vis) {
    // multiple scattering leaks into shadows
    float visMs = 0.3 + 0.7 * vis;
    return amRatioMist * sF * ((amPhF * vis + amMistMs * visMs) * amLightIrr + amAmbMist * amSkyGate);
}

// Aerial perspective, closed form, no shadows //
// for clouds, reflections and when Volumetric Light is off
// rd = world direction, y0 = start height
vec3 amAerial(vec3 rd, float y0, float dist, bool withAir, bool withMist, out vec3 T) {
    vec3  tsR = vec3(0.0);
    float tsM = 0.0, tsF = 0.0;
    #ifdef atmosphereFog
    if (withAir) {
        tsR = amSigmaR * amExpColumn(y0, rd.y, dist, amSeaLevel, amAirHeight);
        tsM = amSigmaM * amExpColumn(y0, rd.y, dist, amSeaLevel, amHazeHeight);
    }
    #endif
    if (withMist && amSigmaMist > 0.0) {
        tsF = amSigmaMist * amExpColumn(y0, rd.y, dist, amSeaLevel, amMistH);
    }
    vec3 tau = amAirExt(tsR, tsM) + vec3(tsF);
    T = exp(-tau);
    // mixture assumed constant along the ray
    vec3 src = amSourceAir(tsR, tsM, 1.0, amSkyGate) + amSourceMist(tsF, 1.0);
    return src * amExpInteg(tau);
}

#endif
