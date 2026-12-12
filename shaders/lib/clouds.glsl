#include "/lib/wxRain.glsl"
// Dimension specific clouds //
#if defined NETHER
    #include "/lib/nether/clouds.glsl"
#elif defined END
    #include "/lib/end/clouds.glsl"
#else

#if cloudQuality == 1 // Low
  #define cloudUpscale 6
  #define cloudSteps 20
  #define cloudLightSteps 4
  #define cloudStepsCeil 96
  #define cloudAccumLimit 44
#elif cloudQuality == 2 // Default
  #define cloudUpscale 4
  #define cloudSteps 24
  #define cloudLightSteps 5
  #define cloudStepsCeil 96
  #define cloudAccumLimit 20
#elif cloudQuality == 3 // High
  #define cloudUpscale 3
  #define cloudSteps 30
  #define cloudLightSteps 7
  #define cloudStepsCeil 112
  #define cloudAccumLimit 20
#elif cloudQuality == 4 // Ultra
  #define cloudUpscale 2
  #define cloudSteps 30
  #define cloudLightSteps 7
  #define cloudStepsCeil 112
  #define cloudAccumLimit 20
#elif cloudQuality == 5 // Full Resolution
  #define cloudUpscale 1
  #define cloudSteps 40
  #define cloudLightSteps 10
  #define cloudStepsCeil 160
  #define cloudAccumLimit 0
#endif

#if cloudUpscale == 6
const ivec2 vcCheckerTable[36] = ivec2[36](
    ivec2(3,3), ivec2(0,0), ivec2(0,3), ivec2(3,0), ivec2(1,1), ivec2(1,4),
    ivec2(2,2), ivec2(2,5), ivec2(4,1), ivec2(4,4), ivec2(5,2), ivec2(5,5),
    ivec2(0,1), ivec2(0,2), ivec2(0,4), ivec2(0,5), ivec2(1,0), ivec2(1,2),
    ivec2(1,3), ivec2(1,5), ivec2(2,0), ivec2(2,1), ivec2(2,3), ivec2(2,4),
    ivec2(3,1), ivec2(3,2), ivec2(3,4), ivec2(3,5), ivec2(4,0), ivec2(4,2),
    ivec2(4,3), ivec2(4,5), ivec2(5,0), ivec2(5,1), ivec2(5,3), ivec2(5,4));
#elif cloudUpscale == 4
const ivec2 vcCheckerTable[16] = ivec2[16](
    ivec2(0,0), ivec2(2,0), ivec2(0,2), ivec2(2,2),
    ivec2(1,1), ivec2(3,1), ivec2(1,3), ivec2(3,3),
    ivec2(1,0), ivec2(3,0), ivec2(1,2), ivec2(3,2),
    ivec2(0,1), ivec2(2,1), ivec2(0,3), ivec2(2,3));
#elif cloudUpscale == 3
const ivec2 vcCheckerTable[9] = ivec2[9](
    ivec2(0,0), ivec2(2,0), ivec2(0,2), ivec2(2,2), ivec2(1,1),
    ivec2(1,0), ivec2(1,2), ivec2(0,1), ivec2(2,1));
#elif cloudUpscale == 2
const ivec2 vcCheckerTable[4] = ivec2[4](ivec2(0,0), ivec2(1,1), ivec2(1,0), ivec2(0,1));
#elif cloudUpscale == 1
const ivec2 vcCheckerTable[1] = ivec2[1](ivec2(0,0));
#endif
ivec2 vcCheckerOffset(int i) { return vcCheckerTable[i]; }


#define cloudReflStepsCeil 12	// hard march cap for reflections
#define cloudReflDist 4000.0	// the max reflected cloud distance
#define cloudMaxStep 90.0

// Empty space skipping
#define cloudSkipMult 3.5


#include "/lib/cloudCoverage.glsl"
#include "/lib/atmMedium.glsl"

// coverage map from prepare4.csh, r = coverage, g = height development (0 short, 1 tall)
#ifndef cloudCovSamplerDeclared
#define cloudCovSamplerDeclared
uniform sampler2D cloudCovSampler;
#endif

// height for the current column
#define vcVariedTop (vcBase + (vcTopCu - vcBase) * vcHeightFac)

// March ceiling. Includes the headroom where taller clouds rise above the
// normal height, so they aren't clipped!!
#define cloudTop (cloudCumulusTop + (cloudCumulusTop - cloudBottom) * cloudHeightVar)

#define cloudSelfshadow 0.7

// Noise config //
#define cloudNoiseRes 2048.0
#define cloudNoiseYoffset 193.0


#define cloudIso 0.0795775   // isotropic phase value, 1/(4*pi)

#define cloudDetailDist 2500.0    // 3rd detail octave at full strength within this distance, faded out by 1.4x
#define cloudDetail3Weight 0.10   // amplitude of the 3rd octave
#define cloudDetail3EnvGate 0.60  // only run 3rd octave where env < this (fades in over the last 0.15)
#define cloudDetail2Near 3000.0   // 2nd detail octave at full weight within this distance
#define cloudDetail2Far  6000.0   // 2nd octave faded out beyond this
#define cloudShapeOct 0.5         // frequency of the low 'shape' octave
#define cloudShapeWeight 0.5      // how much the shape octave dominates the carve

float vcBayer2(vec2 a) { a = floor(a); return fract(dot(a, vec2(0.5, a.y * 0.75))); }
#define vcBayer4(a)  (vcBayer2(0.5 * (a)) * 0.25 + vcBayer2(a))
#define vcBayer8(a)  (vcBayer4(0.5 * (a)) * 0.25 + vcBayer2(a))

float vcValNoise(vec3 pos) {
	vec3 pi = floor(pos);
	vec3 pf = fract(pos);
	pf = pf * pf * (3.0 - 2.0 * pf);
	float pair = floor(pi.y * 0.5);
	bool  odd  = (pi.y - pair * 2.0) > 0.5;
	vec2  pc   = (pi.xz + pf.xz + pair * vec2(0.0, cloudNoiseYoffset)) / cloudNoiseRes;
	vec2  a    = texture2D(noisetex, pc).rg;
	float b    = texture2D(noisetex, pc + (odd ? vec2(0.0, cloudNoiseYoffset / cloudNoiseRes) : vec2(0.0))).r;
	return mix(odd ? a.g : a.r, odd ? b : a.g, pf.y);
}

float vcValNoiseFine(vec3 pos, float phase) {
	pos.y += phase;
	vec3 pi = floor(pos);
	vec3 pf = fract(pos);
	pf = pf * pf * (3.0 - 2.0 * pf);
	vec2 coord = (pi.xz + pf.xz + pi.y * vec2(0.0, cloudNoiseYoffset)) / cloudNoiseRes;
	vec2 xy = texture2D(noisetex, coord).yx;
	return mix(xy.r, xy.g, pf.y);
}

vec3 vcLatticePos(vec3 wpos, float oct) {
	float cell = cloudDetailCell * vcSizeSqrt / oct;
	vec3 lp;
	lp.xz = (wpos.xz + vcWind) / cell;
	lp.y  = (wpos.y - vcRise) / (cell * cloudDetailVaspect);
	return lp;
}

// Coverage lookup, one fetch from the map instead of the full coverage noise
// falls back to the real thing outside the map, only far light march samples ever hit this
vec2 vcCovAt(vec3 wpos) {
	vec2 uv = (wpos.xz - vcMapOrigin()) / (cloudMapRes * cloudMapTexel);
	const float edge = 1.0 / cloudMapRes;   // keep bilinear filtering inside the map
	if (all(greaterThan(uv, vec2(edge))) && all(lessThan(uv, vec2(1.0 - edge)))) {
		return textureLod(cloudCovSampler, uv, 0.0).rg;
	}
	vec2 s = vcScrollXZ(wpos);
	float c = vcCoverage(s);
	return vec2(c, c > 0.0 ? vcDevelopment(s, c) : 0.5);
}

// Density Model //
float vcCoverageOut = 0.0;
float vcWxLocalOut = 0.0;   // rain cloud at the last density sample
float vcDevOut = 0.0;   // development at the last density sample
float vcHeightFac = 1.0;
bool vcCheapLight = false;
float vcReflectTrans = 1.0;

// vcEnvelope lives in cloudCoverage.glsl, the cloud shadows use it too

float vcDensity(vec3 wpos) {
	vec2  cm = vcCovAt(wpos);   // saves ~6 noise fetches and the warp trig per sample!
	float coverage = cm.r;

	// Simplified density function for reflections
	if (vcCheapLight) {
		if (coverage <= 0.0) return 0.0;
		float relH = (wpos.y - vcBase) / (vcTopCu - vcBase);
		if (relH <= 0.0 || relH >= 1.0) return 0.0;
		vcWxLocalOut = vcWxAt(wpos.xz);
		float env = vcEnvelope(coverage, relH, vcWxLocalOut);
		if (env <= 0.0) return 0.0;
		float e1 = vcValNoiseFine(vcLatticePos(wpos, 1.0), 0.5);	// single octave, no swirl
		float b = vcBil(e1);
		float d = env - b * b * cloudDetail * (0.2 + relH);
		return clamp(d, 0.0, 1.0);
	}

	vcCoverageOut = coverage;
	if (coverage <= 0.0) return 0.0;

	// region, cloud size and each clouds own development, baked into the map now
	float dev = cm.g;
	vcDevOut = dev;
	vcHeightFac = vcHeightFacFromDev(dev);

	float relH = (wpos.y - vcBase) / (vcVariedTop - vcBase);
	if (relH <= 0.0 || relH >= 1.0) return 0.0;

	float wxLocal = vcWxAt(wpos.xz);
	vcWxLocalOut = wxLocal;
	float env = vcEnvelope(coverage, relH, wxLocal);
	if (env <= 0.0) return 0.0;

	vec3 dvec = wpos - cameraPosition;
	float dist2 = dot(dvec, dvec);

	float e0 = vcValNoise(vcLatticePos(wpos, cloudShapeOct));
	float e1 = vcValNoiseFine(vcLatticePos(wpos, 1.0), 0.5);
	float billow = vcBil(e0) * cloudShapeWeight + vcBil(e1) * 0.28;

	// 2nd detail octave, fade out with distance, skip the fetch once it's gone. This skip should save performance
	float w2 = 1.0 - smoothstep(cloudDetail2Near * cloudDetail2Near,
	                            cloudDetail2Far  * cloudDetail2Far, dist2);
	if (w2 > 0.001) {
		vec3 lp2 = vcLatticePos(wpos, 2.2);
		lp2.xz += (e1 - 0.5) * cloudSwirl; // warp fine detail
		billow += vcBil(vcValNoiseFine(lp2, 0.37)) * 0.12 * w2;
	}

	// Height based erosion, so clouds aren't just big smooth bricks
	float carve = cloudDetail * (0.2 + relH) * (1.0 - wxLocal * 0.22);
	// cloud types
	carve *= 1.0 + (dev - 0.5) * 0.35 * cloudSkyVariety;
	carve *= mix(1.0, mix(0.35, 1.4, smoothstep(0.42, 1.3, coverage)), wxLocal);
	float d = env - billow * billow * carve; // squared keeps lobe cores round and dense

	// Gated 3rd octave
	// both gates fade instead of cutting off, this fixes hard cutoff across clouds
	float w3 = (1.0 - smoothstep(cloudDetailDist * cloudDetailDist, 1.96 * cloudDetailDist * cloudDetailDist, dist2))
	         * (1.0 - smoothstep(cloudDetail3EnvGate - 0.15, cloudDetail3EnvGate, env));
	if (w3 > 0.001) {
		float e3 = vcValNoiseFine(vcLatticePos(wpos, 5.0), 0.0);
		billow += vcBil(e3) * cloudDetail3Weight * w3;
		d = env - billow * billow * carve;
	}

	return clamp(d, 0.0, 1.0);
}

// Light march density, uses the coverage and height of the column the light step is actually in
float vcDensityShadowFast(vec3 wpos, float coverage, float dev) {
    if (coverage <= 0.0) return 0.0;
    float top  = vcBase + (vcTopCu - vcBase) * vcHeightFacFromDev(dev);
    float relH = (wpos.y - vcBase) / (top - vcBase);
    if (relH <= 0.0 || relH >= 1.0) return 0.0;
    float env = vcEnvelope(coverage, relH, vcWxLocalOut);   // same weather as the sample it lights
    if (env <= 0.0) return 0.0;
    float b = vcBil(vcValNoiseFine(vcLatticePos(wpos, 1.0), 0.5));   // same as the clouds e1 so self shadowing lines up
    float d = env - b * b * cloudDetail * (0.2 + relH);
    return clamp(d, 0.0, 1.0);
}


// Lighting //
float vcPhaseG(float x, float g) {
	float gg = g * g;
	float r = inversesqrt(-2.0 * (g * x) + (gg + 1.0));
	return (gg * -0.25 / PI + 0.25 / PI) * (r * r * r);
}
// Approximate Mie phase for cloud droplets (Jendersie & d'Eon 2023, droplet diameter 20 um)
float vcPhaseMie(float c) {
    const float gHG = 0.9946, gD = 0.5938, aD = 27.11, wD = 0.4982;
    float hgPart = vcPhaseG(c, gHG);
    float drPart = vcPhaseG(c, gD) * (1.0 + aD * c * c) / (1.0 + aD * (1.0 + 2.0 * gD * gD) / 3.0);
    float mie    = min(mix(hgPart, drPart, wD), 4.0);
    return mix(mie, vcPhaseG(c, -0.4), cloudBackScatter);
}

float vcPhase(float c) {
    float g = 0.8;
    return mix(vcPhaseG(c, g), vcPhaseG(c, -g * 0.5), cloudBackScatter);
}

// Depth toward the sun through the eroded density
float vcLightMarch(vec3 pos, vec3 sunDir, float coverage) {
	// rain cloud is one slab, depth to its top, blended in
	float slabK  = smoothstep(0.5, 0.7, vcWxLocalOut);
	float slabOd = 0.0;
	if (slabK > 0.0) {
        float toTop = max(vcVariedTop - pos.y, 0.0) / max(abs(sunDir.y), 0.15);
        slabOd = toTop * coverage * cloudDensity * cloudSelfshadow * 0.11 * (1.0 + vcWxLocalOut * 2.6);
        if (slabK >= 1.0) return slabOd;
    }
    float od = 0.0;
    float stepSize = (vcTopCu - vcBase) / float(cloudLightSteps) * 0.6;
    float layerTop = cloudTop + vcWxBase;
    for (int i = 0; i < cloudLightSteps; i++) {
        pos += sunDir * stepSize;
        // left the layer, nothing past here can shadow us. usually ends after 2-3 steps when the sun is high
        if (pos.y >= layerTop || pos.y <= vcBase) break;
        vec2 cm = vcCovAt(pos);
        od += vcDensityShadowFast(pos, cm.r, cm.g) * stepSize;
        stepSize *= 1.7;
    }
    return mix(od * cloudDensity * cloudSelfshadow, slabOd, slabK);
}

// Curved cloud layer //
// the layer is a shell around a small planet under the camera (y = 0 is the surface), so horizon rays
// actually hit the clouds instead of marching forever. The march uses flattened coords, real xz with altitude as y

// ray vs sphere, ray starts at (0, roY, 0). returns (near, far), -1 on a miss
vec2 vcShell(float roY, float rdY, float r) {
	float b = roY * rdY;
	float c = (roY - r) * (roY + r);   // factored, otherwise float precision falls apart at planet scale
	float h = b * b - c;
	if (h < 0.0) return vec2(-1.0);
	h = sqrt(h);
	return vec2(-b - h, -b + h);
}

vec3 vcFlatten(vec3 p) {
	vec3 d = vec3(p.x - cameraPosition.x, p.y + cloudPlanetRadius, p.z - cameraPosition.z);
	return vec3(p.x, length(d) - cloudPlanetRadius, p.z);
}

// Sunlight at cloud altitude //
uniform sampler2D colortex14;   // transmittance LUT

#ifndef sunAdapt
#define sunAdapt 0.5
#endif

// same hue as the ground sunlight (atmSunColor white balance + sunAdapt) but from the cloud height
vec3 vcSunHueAt(float r, float mu, vec2 res) {
	const vec3 lw = vec3(0.2126, 0.7152, 0.0722);
	vec3 tr  = atmFetchTrans(colortex14, res, r, clamp(mu, -1.0, 1.0));
	vec3 ref = atmFetchTrans(colortex14, res, r, 1.0);
	vec3 bal = tr / max(ref, vec3(1e-4));
	float l0 = dot(tr, lw), l1 = dot(bal, lw);
	bal *= (l1 > 1e-4) ? (l0 / l1) : 1.0;
	tr = mix(tr, bal, mix(0.15, 0.45, smoothstep(0.1, 0.7, mu)));

	float L = dot(tr, lw);
	vec3 hue = (L > 1e-5) ? tr / L : vec3(1.0);
	float mx = max(max(hue.r, hue.g), hue.b);
	float mn = min(min(hue.r, hue.g), hue.b);
	float chroma = (mx > 1e-4) ? (mx - mn) / mx : 0.0;
	return mix(hue, vec3(1.0), chroma * sunAdapt);
}

vec4 vcCloudRay(vec3 worldDir, float terrainDist, float dither, int steps, float sunElevY, out float apparentDist) {

    apparentDist = 1e6;
    vcWxInit();

	vec2 res         = vec2(viewWidth, viewHeight);
	vec3 sunDirTrue  = normalize(mat3(gbufferModelViewInverse) * sunPosition);

	// Use the true sun until it's well under the horizon, then the moon. Clouds still see the sun for a bit after sunset,
	// and at -0.06 both lights are dark so the switch is invisible
	vec3 shadowDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
	vec3 sunDir    = (sunDirTrue.y > -0.06) ? sunDirTrue : shadowDir;

	vec3  backScatter = vec3(0.0);
	float backTrans   = 1.0;

	float camY = cameraPosition.y;
	float dy   = worldDir.y;

	// curved shell entry/exit
	float layerTop = cloudTop + vcWxBase;
	float roY  = cloudPlanetRadius + camY;
	vec2  sIn  = vcShell(roY, dy, cloudPlanetRadius + vcBase);
	vec2  sOut = vcShell(roY, dy, cloudPlanetRadius + layerTop);

	float entryT, exitT;
	if (camY < vcBase) {
		// below the layer
		entryT = sIn.y;
		exitT  = sOut.y;
	} else if (camY < layerTop) {
		// inside the layer, leave through the base or the top
		entryT = 0.0;
		exitT  = (sIn.x > 0.0) ? sIn.x : sOut.y;
	} else {
		// above the layer
		if (sOut.y <= 0.0) return vec4(backScatter, backTrans);
		entryT = max(sOut.x, 0.0);
		exitT  = (sIn.x > 0.0) ? sIn.x : sOut.y;
	}
	entryT = max(entryT, 0.0);
	exitT  = min(exitT, terrainDist);
	if (entryT >= exitT) return vec4(backScatter, backTrans);
	// is this ray wholly on one side of the band
	{
		float along = dot(worldDir.xz, vcFrontAxis);
		vcFrontRay(entryT * along, min(exitT, 1.0e6) * along);
	}

	// only fade where the planet itself blocks the view
	float groundDip = -sqrt(2.0 * max(camY, 1.0) / cloudPlanetRadius);
	float horizon = smoothstep(groundDip - 0.01, groundDip + 0.01, dy);
	// fade out like the sky near its horizon
	float skyHorizonFade = smoothstep(0.0, 0.04, dy);
	horizon *= mix(skyHorizonFade, 1.0, smoothstep(vcBase - 50.0, vcBase, camY));
	if (horizon <= 0.001) return vec4(backScatter, backTrans);

	float cosT  = dot(worldDir, sunDir);
	// fair (C) and rain (R) lighting, mixed per sample while a band is in sight
	// wxRay = the weather when it's the same everywhere, -1 while a band moves
	float wxRay = (vcFrontRayConst >= 0.0) ? vcFrontRayConst : vcFrontConst;
	#ifdef cloudPhysicalScattering
	float phaseC = vcPhaseMie(cosT);
	#else
	float phaseC = vcPhase(cosT);
	#endif
	float phase = mix(phaseC, cloudIso, max(wxRay, 0.0) * 0.9);

	float cloudSunUp    = smoothstep(0.005, 0.03, sunElevation);   // ambient still uses the ground sun

	// Sunlight at cloud height, less haze than at the ground so low sun stays warmer and brighter,
	// and the sun sets sunDip later up there
	float cloudAltKm = max(0.5 * (vcBase + vcTopCu) - 63.0, 0.0) * 0.001;
	float rCloud     = atmosRg + 0.0005 + cloudAltKm;
	float sunDip     = sqrt(2.0 * (rCloud - atmosRg) / rCloud);
	float ySun       = sunDirTrue.y + sunDip;
	float sunUpCloud = smoothstep(-0.08, 0.08, ySun) * smoothstep(0.005, 0.03, ySun);
	vec3  sunHueCloud = (sunUpCloud > 0.0) ? vcSunHueAt(rCloud, sunDirTrue.y, res) : vec3(1.0);

	vec3 sunColorC = (sunHueCloud * sunUpCloud + atmMoonLight * atmMoon * 0.4) * cloudSunBrightness;
	vec3 sunColor  = sunColorC * (1.0 - max(wxRay, 0.0) * 0.97);

	float cloudTwGain = atmTwilightGain(sunDirTrue.y);
	// sky light from the whole dome (per frame! saves a ton on performance)
	vec3 skyAmb  = atmCloudAmbFrame * 0.72 * cloudTwGain;
	float skyLum = max(dot(skyAmb, vec3(0.2126, 0.7152, 0.0722)), 1e-4);
	float lowSun = 1.0 - smoothstep(0.0, 0.40, sunDirTrue.y);

	float sunL   = max(dot(sunColorC, vec3(0.2126, 0.7152, 0.0722)), 1e-4);
	vec3  sunHue = sunColorC / sunL;

	#define duskOnset  0.16   // begins fading in below this sun height
	#define duskPeak   0.00   // full at/below this
	#define duskEnd   -0.12   // fades back out once the sun is well under

	float goldenHour = smoothstep(duskOnset, duskPeak, sunDirTrue.y)
	                 * smoothstep(duskEnd,   duskPeak, sunDirTrue.y);

	vec3 ambTop = skyAmb * mix(0.85, cloudAmbient * (1.0 - 0.6 * goldenHour), cloudSunUp)
	            + sunHue * skyLum * cloudAmbient * (2.6 * goldenHour * cloudSunUp);

	vec3 ambBot = skyAmb * mix(0.60, cloudAmbient * mix(0.55, 0.85, lowSun), cloudSunUp);
	    // ambBot += sunHue * skyLum * (0.8 * goldenHour);

	vec3 nightAmb = atmMoonSky(vec3(0.0, 1.0, 0.0), -sunDirTrue) * atmMoon;
		 ambTop += nightAmb;
		 ambBot += nightAmb * 0.55;

    // thunderstorms
    ambBot *= 1.0 - 0.55 * atmStorm;
    ambTop *= 1.0 - 0.45 * atmStorm;
    vec3 ocAmb   = atmosOvercastTint * atmOvercastLum(sunElevY);
    vec3 ambBotC = ambBot, ambTopC = ambTop;
    vec3 ambBotR = ocAmb * 0.38 * (1.0 - 0.55 * atmStorm);
    vec3 ambTopR = ocAmb * 1.45 * (1.0 - 0.45 * atmStorm);
    {
        float oa = smoothstep(0.0, 0.55, max(wxRay, 0.0));
        ambBot = mix(ambBotC, ambBotR, oa);
        ambTop = mix(ambTopC, ambTopR, oa);
    }

	// Adaptive stepping
	float fine   = clamp(190.0 / float(steps), 5.0, cloudMaxStep);
	float t = entryT + fine * dither;
	bool  wasEmpty = true;
	float odPrev   = -1.0;   // last light march, every other cloud sample reuses it
	int   lightTick = 0;

	float transmittance = 1.0;
	vec3  scatter       = vec3(0.0);
	float distSum = 0.0;
	float distWeight = 0.0;

	#ifdef cloudPhysicalScattering
	// Multiple scattering octaves (Wrenninge 2013)
	float msK  = cloudMs * 1.875;
	float rIso = max(wxRay, 0.0) * 0.9;
	vec3  msC  = vec3(0.500, 0.250, 0.125) * msK * vec3(vcPhaseG(cosT, 0.40), vcPhaseG(cosT, 0.20), vcPhaseG(cosT, 0.10));
	vec3  msR  = vec3(0.500, 0.250, 0.125) * msK * cloudIso;
	float ms1  = mix(msC.x, msR.x, rIso);
	float ms2  = mix(msC.y, msR.y, rIso);
	float ms3  = mix(msC.z, msR.z, rIso);
	#else
	float phMid      = mix(phase, cloudIso, 0.5);
	#endif
	float vh         = cosT * 0.5 + 0.5;	// is 0 away from sun, 1 is toward it
	float powderMix  = 0.8 * vh * vh;
	float powderStr  = cloudPowder * (1.0 - max(wxRay, 0.0));
	vec3  directBase = sunColor * 2.4;
	float densMul    = cloudDensity * (1.0 + max(wxRay, 0.0) * 1.1);
	float aoStr      = cloudAmbOcclusion * (1.0 - 0.5 * max(wxRay, 0.0));

	for (int i = 0; i < cloudStepsCeil; i++) {
		if (t >= exitT) break;
		if (vcCheapLight && i >= cloudReflStepsCeil) break;

		// Distance LOD, keep clouds that are closer at the normal step, reduce far ones
		float lod     = 1.0 + max(t - 2000.0, 0.0) * (1.0 / 1800.0);   // far clouds are small and hazy
		float fineT   = min(fine * lod, cloudMaxStep);
		float coarseT = fineT * cloudSkipMult;

		// flattened onto the curved layer
		vec3 pos = vcFlatten(cameraPosition + worldDir * t);
		float density = vcDensity(pos);

		if (density <= 0.0) {
			wasEmpty = true;
			odPrev = -1.0;
			t += coarseT;	// skip empty air
			continue;
		}

		if (wasEmpty && coarseT > fineT) {
			t = max(entryT, t - coarseT + fineT);
			wasEmpty = false;
			continue;
		}
		wasEmpty = false;

		// band in sight, this sample's own mix
		if (wxRay < 0.0) {
			float w = vcWxLocalOut;
			// the band shades fair cloud next to it when the sun is behind it
			float tS   = clamp((vcTopCu - pos.y) / max(sunDir.y, 0.05), 0.0, 15000.0);
			float wxSun = max(w, vcWxAt(pos.xz + sunDir.xz * tS));
			phase      = mix(phaseC, cloudIso, w * 0.9);
			directBase = sunColorC * (2.4 * (1.0 - wxSun * 0.97));
			densMul    = cloudDensity * (1.0 + w * 1.1);
			powderStr  = cloudPowder * (1.0 - w);
			aoStr      = cloudAmbOcclusion * (1.0 - 0.5 * w);
			float oa   = smoothstep(0.0, 0.55, w);
			ambBot     = mix(ambBotC, ambBotR, oa);
			ambTop     = mix(ambTopC, ambTopR, oa);
			#ifdef cloudPhysicalScattering
			ms1 = mix(msC.x, msR.x, w * 0.9); ms2 = mix(msC.y, msR.y, w * 0.9); ms3 = mix(msC.z, msR.z, w * 0.9);
			#else
			phMid = mix(phase, cloudIso, 0.5);
			#endif
		}

        float extinction = density * densMul;

		float relH = clamp((pos.y - vcBase) / (vcVariedTop - vcBase), 0.0, 1.0);

		// shower clouds, denser and darker toward the base
		float showerDark = 1.0;
		#ifdef rainShafts
		if (!vcCheapLight) {
			// only thick cloud, scaled by density and coverage, never below 60%
			float thick = smoothstep(0.12, 0.45, density) * smoothstep(0.55, 0.85, vcCoverageOut);
			float sc = clamp(vcShowerCore(vec2(vcCoverageOut, vcDevOut), vcWxLocalOut), 0.0, 1.0) * thick;
			extinction *= 1.0 + 0.4 * sc;
			float low = 1.0 - relH;
			showerDark = max(1.0 - sc * (0.15 + 0.25 * low * low), 0.6);
		}
		#endif

		// Contribution-gated lighting, switched to using the cheap analytic estimate instead of a
		// full light march.
		// light march every other sample, the one in between is only a few metres away
		float odSun;
		if (vcCheapLight || transmittance < 0.3) {
			odSun = density * cloudDensity * 24.0;
		} else if ((lightTick++ & 1) == 1 && odPrev >= 0.0) {
			odSun = odPrev;
		} else {
			odSun  = vcLightMarch(pos, sunDir, vcCoverageOut);
			odPrev = odSun;
		}

		// Multiple scattering
		#ifdef cloudPhysicalScattering
		float e3 = exp(-odSun * 0.125);
		float e2 = e3 * e3;
		float e1 = e2 * e2;
		float scatterSun = (e1 * e1) * phase
		                 + e1 * ms1
		                 + e2 * ms2
		                 + e3 * ms3;
		#else
		float msW1       = 0.80 * cloudMs;
		float msW2       = 0.45 * cloudMs;
		float scatterSun = exp(-odSun)          * phase
		                 + exp(-odSun * 0.40) * phMid   * msW1
		                 + exp(-odSun * 0.08) * cloudIso * msW2;
		#endif

		// Powder
        float powder = density / (density + 0.15);
        powder = mix(powder, 1.0, powderMix);
        scatterSun *= mix(1.0, powder, powderStr);

		vec3 ambient = mix(ambBot, ambTop, relH);
		// Ambient occlusion, cloud above this point darkens the base of tall clouds
		// and density stands in for how deep inside we are (fluffy edges, darker cores)
		if (!vcCheapLight) {
			float above  = (1.0 - relH) * vcCoverageOut * vcCoverageOut * cloudThickness * vcWxThick;
			float ambVis = exp(-above * 0.6 - density * 1.5);
			ambient *= mix(1.0, ambVis, aoStr);
		}
		vec3 direct = directBase * scatterSun;
		vec3 luminance = (ambient + direct) * showerDark;

		float stepT = exp(-extinction * fineT);
		float vis   = transmittance * (1.0 - stepT);
			  distSum    += t * vis;
			  distWeight += vis;
			  scatter += transmittance * luminance * (1.0 - stepT);
			  transmittance *= stepT;

		if (transmittance < (vcCheapLight ? 0.10 : 0.02)) break;
			t += fineT;
	}

	float cloudAlpha = 1.0 - transmittance;
	if (cloudAlpha <= 0.001) return vec4(backScatter, backTrans);

	apparentDist = (distWeight <= 0.0) ? 1e6 : distSum / distWeight;

	vec3 cloudColor = scatter / cloudAlpha;

	// distant rain cloud fades into the sky
	if (wxRay != 0.0) {
		vec3  farP = cameraPosition + worldDir * apparentDist;
		float wxFar   = (wxRay >= 0.0) ? wxRay : vcWxAt(farP.xz);
		float k    = wxFar * smoothstep(3000.0, 18000.0, apparentDist) * 0.6;
		if (k > 0.001) {
			// sky as it is where you stand
			vec3 skyB = atmSky(colortex15, res, normalize(vec3(worldDir.x, max(worldDir.y, 0.02), worldDir.z)), sunDirTrue) * cloudTwGain;
			cloudColor = mix(cloudColor, skyB, k);
		}
	}

	// Aerial perspective //
	float airT = exp(-max(apparentDist - 2000.0, 0.0) / cloudHazeDist);

	#ifdef atmosphereFog
	{
		// same air as the terrain fog, closed form along the ray, mist left to the fog pass
		vec3 lightDirAP = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
		amSetup(colortex14, colortex15, res, sunDirTrue, lightDirAP, 1.0);
		// clean air like the sky, no biome dust or after-rain wash
		amSigmaM = amSigmaMBase; amHazeTint = vec3(1.0); amDry = 0.0;
		amRaySetup(colortex15, res, worldDir);
		vec3 apT;
		vec3 apS = amAerial(worldDir, camY, apparentDist, true, false, apT);
		cloudColor = cloudColor * apT + apS;
		cloudAlpha *= horizon;
	}
	#else
	{
		vec3 farCol = mix(atmSky(colortex15, res, worldDir, sunDirTrue) * cloudTwGain, atmosOvercastTint * atmOvercastLum(sunElevY) * 0.333 * (1.0 - 0.5 * atmStorm), wxRain);
		cloudColor = mix(cloudColor, farCol, (1.0 - airT) * 0.85);
		cloudAlpha *= horizon * mix(airT, 1.0, 0.25);
	}
	#endif

	float cumT = 1.0 - cloudAlpha;
	vec3  cumS = cloudColor * cloudAlpha;
	vec3  outS = cumS + cumT * backScatter;
	float outT = cumT * backTrans;
	return vec4(outS, outT);
}

vec4 computeVolumetricClouds(vec3 worldDir, float terrainDist, float dither, int steps, float sunElevY, out float apparentDist) {
	vec4 c = vcCloudRay(worldDir, terrainDist, dither, steps, sunElevY, apparentDist);
	vcFrontRayConst = -1.0;   // per ray shortcut must not leak into fog or shadows
	return c;
}

vec3 vcReprojectCloudAt(vec3 worldDir, float apparentDist, float dt,
                        mat4 prevMV, mat4 prevP, vec3 prevCam) {
    vec3 cloudPos = cameraPosition + worldDir * apparentDist;

    vec2 windPerSec = vcWindDir * (1.044 * cloudWindSpeed * vcGust);   // turning wind
    cloudPos.xz += windPerSec * dt;

    vec4 clip = prevP * prevMV * vec4(cloudPos - prevCam, 1.0);
    if (clip.w <= 0.0) return vec3(0.0);
    vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
    float valid = float(all(greaterThan(uv, vec2(0.0))) && all(lessThan(uv, vec2(1.0))));
    return vec3(uv, valid);
}

// Cloud Reflection Dome //
// the water reads this instead of marching per pixel, filled in composite1 next to the low res clouds
// stereographic, the middle is straight up and the edge of the circle is the horizon
#define vcDomeRes 128
// right of the low res cloud corner, inside the rendered region
#ifdef RENDER_SCALED
ivec2 vcDomeOrigin() { return ivec2(int(rsSize.x) / cloudUpscale + 4, 0); }
#else
ivec2 vcDomeOrigin() { return ivec2(int(viewWidth) / cloudUpscale + 4, 0); }
#endif
vec3 vcDomeDir(ivec2 p) {
    vec2 d = (vec2(p) + 0.5) / float(vcDomeRes) * 2.0 - 1.0;
    float r2 = dot(d, d);
    if (r2 > 1.0) { d *= inversesqrt(r2); r2 = 1.0; }   // corners hold the horizon
    return normalize(vec3(2.0 * d.x, max(1.0 - r2, 0.001), 2.0 * d.y));
}

vec3 vcReflectClouds(vec3 baseReflSky, vec3 reflWorldDir, float dither, float sunElevY) {
    if (reflWorldDir.y <= 0.0) return baseReflSky;
    vcCheapLight = true;
    float ignoredDist;
    vec4 c = computeVolumetricClouds(reflWorldDir, cloudReflDist, dither, cloudReflSteps, sunElevY, ignoredDist);
    vcCheapLight = false;
    vcReflectTrans = c.a;
    return baseReflSky * c.a + c.rgb;
}

#endif // overworld clouds
