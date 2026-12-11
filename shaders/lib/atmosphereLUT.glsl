#include "/lib/wxRain.glsl"
#define atmosPi 3.14159265

#define atmosRainMie 2.2
#define atmosRainG 0.30
#define atmosOvercastTint vec3(0.94, 0.97, 1.03)
#define atmosApNightSky vec3(0.012, 0.017, 0.030)
#define atmosOvercastGain 0.62
#define atmosOvercastBlend 0.98
#define atmosOvercastNight 0.2

bool atmWantBand = true;

#define atmosSkyBrightness 20.0   // overall sky radiance
#define atmosSunBrightness 22.0   // direct sunlight strength

// LUT Dimensions //
const vec2 atmosTransSize = vec2(256.0, 64.0);
const vec2 atmosMsSize    = vec2(32.0, 32.0);
const vec2 atmosSkySize   = vec2(192.0, 108.0);

const vec2 atmosTransOrg = vec2(0.0, 0.0);  // colortex14 (top-left)
const vec2 atmosMsOrg    = vec2(0.0, 64.0); // colortex14 (just below transmittance)
const vec2 atmosSkyOrg   = vec2(0.0, 0.0);  // colortex15 (top-left)

// medium //
const float atmosRg = 6360.0;    // ground radius (in km)
const float atmosRt = 6460.0;    // top of atmosphere (in km)

const vec3  atmosRayS = vec3(5.802e-3, 13.558e-3, 33.10e-3);
const float atmosMieS = 3.996e-3;
const float atmosMieE = 4.440e-3;
const vec3  atmosOzoA = vec3(0.650e-3, 1.881e-3, 0.085e-3);
const float atmosHr = 8.0;
const float atmosHm = 1.2;
const float atmosMieG = 0.80;

void atmMedium(float h, out vec3 rayS, out float mieS, out vec3 extinction) {
    h = max(h, 0.0);
    float dRay = exp(-h / atmosHr);

    float dMie = exp(-h / atmosHm) + wxRain * exp(-h / 0.6) * 0.35;
    float dOzo = max(0.0, 1.0 - abs(h - 25.0) / 15.0);

    float mieMul = mix(1.0, atmosRainMie, wxRain);

    rayS = atmosRayS * dRay;
    mieS = atmosMieS * dMie * mieMul;
    extinction = rayS + vec3(atmosMieE * dMie * mieMul) + atmosOzoA * dOzo * (1.0 - wxRain * 0.8);
}

float atmRaySphere(vec3 ro, vec3 rd, float rad) {
    float b = dot(ro, rd);
    float c = dot(ro, ro) - rad * rad;
    float d = b * b - c;
    if (d < 0.0) return -1.0;
    d = sqrt(d);
    float t0 = -b - d;
    float t1 = -b + d;
    if (t1 < 0.0) return -1.0;
    return (t0 < 0.0) ? t1 : t0;
}

float atmPhaseR(float mu) { return 3.0 / (16.0 * atmosPi) * (1.0 + mu * mu); }
float atmPhaseM(float mu, float g) {
    float g2 = g * g;
    float num = 3.0 * (1.0 - g2) * (1.0 + mu * mu);
    float den = 8.0 * atmosPi * (2.0 + g2) * pow(max(1.0 + g2 - 2.0 * g * mu, 1e-4), 1.5);
    return num / den;
}

// convert a LUT uv into a normalised buffer coord
vec2 atmLutCoord(vec2 uv, vec2 org, vec2 size, vec2 res) {
    uv = clamp(uv, 0.5 / size, 1.0 - 0.5 / size);
    return (org + uv * size) / res;
}

// Transmittance LUT //
vec3 atmTransmittanceToTop(float r, float mu) {
    vec3 ro = vec3(0.0, r, 0.0);
    vec3 rd = vec3(sqrt(max(1.0 - mu * mu, 0.0)), mu, 0.0);
    float t = atmRaySphere(ro, rd, atmosRt);
    if (t <= 0.0) return vec3(1.0);
    const int atmSteps = 40;
    float seg = t / float(atmSteps);
    vec3 od = vec3(0.0);
    for (int i = 0; i < atmSteps; i++) {
        vec3 p = ro + rd * (float(i) + 0.5) * seg;
        float h = length(p) - atmosRg;
        vec3 rayS; float mieS; vec3 ext;
        atmMedium(h, rayS, mieS, ext);
        od += ext * seg;
    }
    return exp(-od);
}

void atmTransUvToRMu(vec2 uv, out float r, out float mu) {
    float H = sqrt(atmosRt * atmosRt - atmosRg * atmosRg);
    float rho = H * uv.y;
    r = sqrt(rho * rho + atmosRg * atmosRg);
    float dMin = atmosRt - r;
    float dMax = rho + H;
    float d = dMin + uv.x * (dMax - dMin);
    mu = (d == 0.0) ? 1.0 : (H * H - rho * rho - d * d) / (2.0 * r * d);
    mu = clamp(mu, -1.0, 1.0);
}
vec2 atmTransRMuToUv(float r, float mu) {
    float H = sqrt(atmosRt * atmosRt - atmosRg * atmosRg);
    float rho = sqrt(max(r * r - atmosRg * atmosRg, 0.0));
    float d = -mu * r + sqrt(max(r * r * (mu * mu - 1.0) + atmosRt * atmosRt, 0.0));
    float dMin = atmosRt - r;
    float dMax = rho + H;
    float xMu = (dMax - dMin <= 0.0) ? 0.0 : (d - dMin) / (dMax - dMin);
    float xR = rho / H;
    return clamp(vec2(xMu, xR), 0.0, 1.0);
}

vec3 atmGenTransmittance(vec2 uv) {
    float r, mu;
    atmTransUvToRMu(uv, r, mu);
    return atmTransmittanceToTop(r, mu);
}

vec3 atmFetchTrans(sampler2D tex, vec2 res, float r, float mu) {
    vec2 uv = atmTransRMuToUv(r, mu);
    return texture2D(tex, atmLutCoord(uv, atmosTransOrg, atmosTransSize, res)).rgb;
}

// Inline transmittance from point p toward dir
vec3 atmTransmittanceInline(vec3 p, vec3 dir) {
    float t = atmRaySphere(p, dir, atmosRt);
    if (t <= 0.0) return vec3(1.0);
    const int N = 12;
    float seg = t / float(N);
    vec3 od = vec3(0.0);
    for (int i = 0; i < N; i++) {
        vec3 s = p + dir * (float(i) + 0.5) * seg;
        float h = length(s) - atmosRg;
        vec3 rs; float ms; vec3 ext;
        atmMedium(h, rs, ms, ext);
        od += ext * seg;
    }
    return exp(-od);
}

// Multiple Scatter LUT //
vec3 atmGenMultiScatter(vec2 uv) {
    float cosSun = uv.x * 2.0 - 1.0;
    float r = mix(atmosRg + 0.001, atmosRt, uv.y);
    vec3 sunDir = vec3(sqrt(max(1.0 - cosSun * cosSun, 0.0)), cosSun, 0.0);
    vec3 ro = vec3(0.0, r, 0.0);

    const int SQ = 4;
    const int atmSteps = 12;
    vec3 lumTotal = vec3(0.0);
    vec3 fmsTotal = vec3(0.0);
    float invN = 1.0 / float(SQ * SQ);

    for (int i = 0; i < SQ; i++)
    for (int j = 0; j < SQ; j++) {
        float u0 = (float(i) + 0.5) / float(SQ);
        float u1 = (float(j) + 0.5) / float(SQ);
        float cosT = 1.0 - 2.0 * u0;
        float sinT = sqrt(max(1.0 - cosT * cosT, 0.0));
        float phi = 2.0 * atmosPi * u1;
        vec3 rd = vec3(sinT * cos(phi), cosT, sinT * sin(phi));

        float tEnd = atmRaySphere(ro, rd, atmosRt);
        float tG = atmRaySphere(ro, rd, atmosRg);
        if (tG > 0.0) tEnd = min(tEnd, tG);
        if (tEnd <= 0.0) continue;
        float seg = tEnd / float(atmSteps);

        vec3 tr = vec3(1.0);
        vec3 lum = vec3(0.0);
        vec3 fms = vec3(0.0);
        for (int s = 0; s < atmSteps; s++) {
            vec3 p = ro + rd * (float(s) + 0.5) * seg;
            float rp = length(p);
            float h = rp - atmosRg;
            vec3 rayS; float mieS; vec3 ext;
            atmMedium(h, rayS, mieS, ext);
            vec3 sampleTr = exp(-ext * seg);
            vec3 scat = rayS + vec3(mieS);

            vec3 sInt = (scat - scat * sampleTr) / max(ext, vec3(1e-6));
            fms += tr * sInt;

            vec3 sunTr = atmTransmittanceInline(p, sunDir);
            float shadow = (atmRaySphere(p, sunDir, atmosRg) > 0.0) ? 0.0 : 1.0;
            lum += tr * shadow * sunTr * scat * (1.0 / (4.0 * atmosPi))
                 * (vec3(1.0) - sampleTr) / max(ext, vec3(1e-6));

            tr *= sampleTr;
        }
        lumTotal += lum * invN;
        fmsTotal += fms * invN;
    }

    return lumTotal / max(vec3(1.0) - fmsTotal, vec3(1e-4));
}

vec3 atmFetchMS(sampler2D tex, vec2 res, float r, float cosSun) {
    vec2 uv = vec2(cosSun * 0.5 + 0.5, clamp((r - atmosRg) / (atmosRt - atmosRg), 0.0, 1.0));
    return texture2D(tex, atmLutCoord(uv, atmosMsOrg, atmosMsSize, res)).rgb;
}

// Skyview LUT //
vec3 atmSkyViewDir(vec2 uv) {
    float az = uv.x * 2.0 * atmosPi;
    float l = uv.y * 2.0 - 1.0;
    float elev = sign(l) * (l * l) * (atmosPi * 0.5);
    float ce = cos(elev);
    return vec3(ce * cos(az), sin(elev), ce * sin(az));
}
vec2 atmSkyViewUv(vec3 rd) {
    float elev = asin(clamp(rd.y, -1.0, 1.0));
    float l = sqrt(abs(elev) / (atmosPi * 0.5)) * sign(elev);
    float az = atan(rd.z, rd.x);
    if (az < 0.0) az += 2.0 * atmosPi;
    return clamp(vec2(az / (2.0 * atmosPi), l * 0.5 + 0.5), 0.0, 1.0);
}

// (sun at azimuth 0).
vec3 atmGenSkyView(vec2 uv, vec3 sunDir, float camAltKm, sampler2D transTex, sampler2D msTex, vec2 res) {
    vec3 rd = atmSkyViewDir(uv);
    float r = atmosRg + max(camAltKm, 0.003);
    vec3 ro = vec3(0.0, r, 0.0);

    float tEnd = atmRaySphere(ro, rd, atmosRt);
    float tG = atmRaySphere(ro, rd, atmosRg);
    if (tG > 0.0) tEnd = min(tEnd, tG);
    if (tEnd <= 0.0) tEnd = 1.0;

    const int atmSteps = 32;
    float seg = tEnd / float(atmSteps);
    float mu = dot(rd, sunDir);
    float pr = atmPhaseR(mu);
    float pm = atmPhaseM(mu, mix(atmosMieG, atmosRainG, wxRain));

    vec3 tr = vec3(1.0);
    vec3 L = vec3(0.0);
    for (int s = 0; s < atmSteps; s++) {
        vec3 p = ro + rd * (float(s) + 0.5) * seg;
        float rp = length(p);
        float h = rp - atmosRg;
        vec3 rayS; float mieS; vec3 ext;
        atmMedium(h, rayS, mieS, ext);
        vec3 sampleTr = exp(-ext * seg);

        float muSun = dot(normalize(p), sunDir);
        vec3 sunTr = atmFetchTrans(transTex, res, rp, muSun);
        float shadow = (atmRaySphere(p, sunDir, atmosRg) > 0.0) ? 0.0 : 1.0;

        vec3 scatSun = (rayS * pr + vec3(mieS) * pm) * sunTr * shadow;
        vec3 ms = atmFetchMS(msTex, res, rp, muSun) * (rayS + vec3(mieS));

        vec3 sInt = scatSun + ms;
        vec3 integ = (sInt - sInt * sampleTr) / max(ext, vec3(1e-6));
        L += tr * integ;
        tr *= sampleTr;
    }
    return L * atmosSkyBrightness;
}

float atmOvercastLum(float sunElevY) {
    float day = smoothstep(-0.10, 0.18, sunElevY);
    float lum = 0.10 + 2.30 * pow(max(sunElevY, 0.0), 0.62);
    return (lum * day + atmosOvercastNight) * atmosOvercastGain;
}

float atmSkyWx = -1.0;   // set per direction by wxSkyDir, -1 = weather overhead
vec3 atmSky(sampler2D skyViewTex, vec2 res, vec3 rd, vec3 sunDir) {
    vec3 up = vec3(0.0, 1.0, 0.0);
    vec3 sunAz = normalize(vec3(sunDir.x, 0.0, sunDir.z));
    if (length(vec3(sunDir.x, 0.0, sunDir.z)) < 1e-3) sunAz = vec3(1.0, 0.0, 0.0);
    vec3 right = normalize(cross(up, sunAz));
    vec3 local = vec3(dot(rd, sunAz), rd.y, dot(rd, right));
    vec2 uv = atmSkyViewUv(local);
    vec3 sky = texture2D(skyViewTex, atmLutCoord(uv, atmosSkyOrg, atmosSkySize, res)).rgb;

    // At and below the horizon the LUT has no data
    // the LUT row at 0 comes out dark orange, sample above it
    vec3 horizonCol = texture2D(skyViewTex,
        atmLutCoord(atmSkyViewUv(normalize(vec3(local.x, 0.04, local.z))), atmosSkyOrg, atmosSkySize, res)).rgb;
    float below = smoothstep(0.04, -0.0, rd.y);
    vec3 col = mix(sky, horizonCol, below);

    // overcast in this direction, else overhead
    float oa = smoothstep(0.0, 0.55, atmSkyWx >= 0.0 ? atmSkyWx : wxRain);
    if (oa > 0.001) {
        float ref = atmOvercastLum(sunDir.y);

        float cosZ = clamp(rd.y, 0.0, 1.0);
        float cie  = (1.0 + 2.0 * cosZ) / 3.0;
        vec3 oc = atmosOvercastTint * (ref * cie);

        col = mix(col, oc, oa * atmosOvercastBlend);
    }

    return col;
}

vec3 atmMoonSky(vec3 rd, vec3 moonDir) {
    float up = clamp(rd.y * 0.5 + 0.5, 0.0, 1.0);
    vec3 tint = vec3(0.05, 0.09, 0.20);
    float glow = atmPhaseM(dot(rd, moonDir), 0.6) * 0.5;
    float moonUp = clamp(moonDir.y * 2.0, 0.0, 1.0);
    float tintUp = smoothstep(0.0, 0.12, moonDir.y);
    return tint * up * tintUp + vec3(0.25, 0.30, 0.45) * glow * moonUp;
}


#include "/lib/storm.glsl"

// Twilight adaptation //
const float atmSkyLogTab[11] = float[11](-7.710, -4.821, -2.845, -1.531, -0.871, -0.520, -0.316, -0.183, -0.090, -0.016, 0.0);
float atmTwilightGain(float sunY) {
    if (sunY >= 0.28 || sunY <= -0.10 || wxRain >= 1.0) return 1.0;
    float x = clamp((sunY + 0.12) / 0.04, 0.0, 10.0);
    float logRel = 0.0;
    for (int i = 0; i < 11; i++) logRel += atmSkyLogTab[i] * max(1.0 - abs(x - float(i)), 0.0);
    float g = clamp(exp(-logRel * skyTwilightAdapt), 1.0, skyTwilightMax);
    g = mix(g, 1.0, smoothstep(0.02, -0.10, sunY));
    g = 1.0 + (g - 1.0) * (1.0 - 0.75 * smoothstep(0.0, 0.10, sunY));
    return mix(g, 1.0, wxRain);
}

vec3 atmSkyFinish(vec3 sky, vec3 rd, vec3 sunDir, vec3 moonDir) {
    float twGain = atmTwilightGain(sunDir.y);
    if (twGain > 1.0) {
        float twLum  = dot(sky, vec3(0.2126, 0.7152, 0.0722));
        sky *= 1.0 + (twGain - 1.0) / (1.0 + twLum);
    }
    float night = smoothstep(0.02, -0.10, sunDir.y);
    sky += atmMoonSky(rd, moonDir) * night * (1.0 - wxRain * 0.95);
    // thunderstorms
    sky *= 1.0 - 0.40 * atmStorm;
    return sky;
}

vec3 atmSunColor(sampler2D transTex, vec2 res, vec3 sunDir) {
    float below = smoothstep(-0.06, 0.02, sunDir.y);
    vec3 tr = atmFetchTrans(transTex, res, atmosRg + 0.0005, clamp(sunDir.y, -1.0, 1.0));

    // Chromatic adaptation (von Kries) to the 'high-sun illuminant'
    // I added this since human eyes whitebalance warm colours to neutral colours
    // i.e. the noon sun colouring was physically accurate but looked too yellow
    // We need to adjust for what a human eye would actually see, not what the sun actually emits!!!!!!
    // I miss magic numbers this one hurt my brain :(
    vec3 refWhite = atmFetchTrans(transTex, res, atmosRg + 0.0005, 1.0); // zenith
    vec3 balanced = tr / max(refWhite, vec3(1e-4));

    // this shifts hue only, not brightness
    float l0 = dot(tr,       vec3(0.2126, 0.7152, 0.0722));
    float l1 = dot(balanced, vec3(0.2126, 0.7152, 0.0722));
    balanced *= (l1 > 1e-4) ? (l0 / l1) : 1.0;

    float adapt = mix(0.15, 0.45, smoothstep(0.1, 0.7, sunDir.y));
    tr = mix(tr, balanced, adapt);

    return tr * atmosSunBrightness * below * (1.0 - wxRain * 0.97);
}

// Average sky radiance over the whole upper dome
vec3 atmSkyDome(sampler2D skyViewTex, vec2 res, vec3 sunDir) {
    vec3 acc = vec3(0.0);
    atmWantBand = false;
    for (int i = 0; i < 6; i++) {
        float s = (float(i) + 0.5) / 6.0;
        float c = sqrt(1.0 - s * s);
        for (int j = 0; j < 8; j++) {
            float a = (float(j) + 0.5 * float(i - 2 * (i / 2))) * 0.78539816;
            acc += atmSky(skyViewTex, res, vec3(c * cos(a), s, c * sin(a)), sunDir);
        }
    }
    atmWantBand = true;
    return acc * (1.0 / 48.0);
}

vec3 atmSkyAmbient(sampler2D skyViewTex, vec2 res, vec3 sunDir) {
    vec3 acc = vec3(0.0);
    atmWantBand = false;
    acc += atmSky(skyViewTex, res, vec3(0.0, 1.0, 0.0), sunDir);
    acc += atmSky(skyViewTex, res, normalize(vec3( 0.6, 0.4,  0.0)), sunDir);
    acc += atmSky(skyViewTex, res, normalize(vec3(-0.6, 0.4,  0.0)), sunDir);
    acc += atmSky(skyViewTex, res, normalize(vec3( 0.0, 0.4,  0.6)), sunDir);
    atmWantBand = true;
    return acc * 0.25;
}

// aerial perspective //
#define atmosApHeight 90.0
#define atmosApBaseY 63.0
#define atmosApSourceExposure 1.0
#define atmosApLift 0.06
#define atmosApMatchStart 0.6  
#define atmosApMatchEnd   3.0 
#define atmosApAchromatic 

vec3 atmAerialPBR(vec3 surfaceColor, sampler2D skyViewTex, vec2 res,
                  vec3 rd, float distBlocks, vec3 sunDir, float clearness,
                  float camY, float fragY, out vec3 fogColorOut, float timeFix) {
    float rain    = 1.0 - clearness;
    vec3  moonDir = -sunDir;

    float apH        = atmosApHeight * mix(1.0, 0.45, rain) * (1.0 - 0.25 * atmStorm);
    float avgY       = 0.5 * (camY + fragY);
    float heightFall = exp(-max(avgY - atmosApBaseY, 0.0) / apH);

    float aero    = mix(1.0e-3, 6.0e-3, rain);
    vec3  betaExt = mix(atmosRayS, vec3(0.010), rain * 0.9) + vec3(aero);
    float apDens  = atmosApDensity * mix(1.0, 2.2, rain) * (1.0 + 0.6 * atmStorm);

    float nearGuard = smoothstep(0.0, mix(80.0, 24.0, rain), distBlocks);
    nearGuard *= nearGuard;

    float column   = distBlocks * apDens * heightFall * nearGuard;
    float colScalar = length(betaExt) * column;

    float keep = 1.0 - smoothstep(atmosApMatchStart, atmosApMatchEnd, colScalar);

    vec3 betaUse = betaExt;
    #ifdef atmosApAchromatic
        vec3 betaGrey = vec3(max(betaExt.r, max(betaExt.g, betaExt.b)));
        betaUse = mix(betaGrey, betaExt, keep);
    #endif

    vec3 trRaw = exp(-betaUse * column);

    // Floor keeps distant terrain readable in mid-range haze
    float floorAmt = mix(0.30, 0.05, rain) * keep;
    vec3  tr = max(trRaw, vec3(floorAmt));

    float lift     = atmosApLift * (1.0 - rain * 0.92) * keep;
    vec3  rdHaze   = normalize(vec3(rd.x, max(rd.y, 0.0) * (1.0 - rain * 0.8) + lift, rd.z));
    vec3  rdSample = normalize(mix(rd, rdHaze, keep));

    atmWantBand = false;
    vec3 skyC = atmSky(skyViewTex, res, rdSample, sunDir);
    atmWantBand = true;

    skyC = atmSkyFinish(skyC, rdSample, sunDir, moonDir);
    skyC *= atmosApSourceExposure;

    float night = smoothstep(0.02, -0.10, sunDir.y);
    skyC += atmosApNightSky * (1.0 - wxRain * 0.6) * night * keep * atmosApSourceExposure;

    float apNight = 1.0 - smoothstep(-0.10, 0.06, sunDir.y);
    float dim     = mix(1.0 - wxRain * 0.15, 1.0, apNight) * timeFix;
    skyC *= mix(1.0, dim, keep);

    // night floor fades in with the night sky
    vec3 nightFloor = mix(atmosApNightSky * 4.0 * night, atmosOvercastTint * 0.03, rain);
    skyC = max(skyC, nightFloor * atmosApSourceExposure * keep);

    fogColorOut = skyC;
    return surfaceColor * tr + skyC * (1.0 - tr);
}