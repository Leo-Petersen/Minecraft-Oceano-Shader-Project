// Cloud coverage //
#ifndef cloudCoverageIncluded
#define cloudCoverageIncluded

#include "/lib/storm.glsl"

#define cloudBottom (300.0 + cloudAltitude)
#define cloudCumulusTop (470.0 + cloudAltitude)

#define cloudRainDrop 0.0 // set to zero for now, makes the transition to rain too abrupt

// settings for varied cloud heights
#define cloudHeightVar 0.55   // [0.15 0.20 0.25 0.30 0.35 0.45 0.50 0.55 0.60 0.70 0.80 0.90 1.00] how far heights vary
#define cloudHeightFreq 0.35  // [0.15 0.20 0.25 0.30 0.35 0.45 0.50 0.60 0.70 0.80 0.90 1.00] size of the tall/short zones, higher = smaller i.e. more 'mixed'
#define cloudHeightBias 0.50  // [0.0 0.15 0.20 0.25 0.30 0.35 0.45 0.50 0.60 0.70 0.80] noise midpoint, lower = more clouds are tall

// How often clouds merge into large connected masses, this has replaced the old crummy cumulonimbus clouds and is based on the actual cloud coverage noise
#define cloudBigClouds 0.65   // [0.00 0.25 0.40 0.55 0.70 0.85 1.00] higher = more/bigger masses
#define cloudBigMerge 0.26    // [0.10 0.18 0.26 0.34 0.45] how strongly a big zone fills in (threshold drop)
// curl the stringy noise contours into distinct rounded clouds instead of long noodles, without this clouds are stupidly long connected strings
#define cloudWarp 1.0         // [0.0 0.5 0.75 1.0 1.4 1.8] destringing swirl strength

#define cloudPuff 0.30        // [0.00 0.10 0.20 0.30 0.40 0.50 0.60 0.70 0.80] gap depth between clouds

// Coverage map //
// must match image.cloudCovImg in shaders.properties!!
#define cloudMapRes 1280.0
// texel size follows the noise size so smaller clouds stay sharp, 32 m at default (+-20 km)
#define cloudMapTexel clamp(32.0 * (cloudSize / 5.0) * (0.0000060 / cloudScale), 12.0, 48.0)

// Day to day sky change and cloud dynamics //
uniform int worldDay;

// set in vcWxInit, global initialisers might not compile in the compute pass
float vcBase = 0.0, vcTopCu = 0.0;
vec2  vcWind = vec2(0.0);
float vcSizeSqrt = 1.0;

float vcWxCover = 0.0, vcWxBig = 0.0, vcWxTall = 0.0, vcWxThick = 1.0, vcWxBase = 0.0;
float vcCoverDrift = 0.0;
vec2  vcDyn1 = vec2(0.0), vcDyn2 = vec2(0.0);
float vcRise = 0.0;
float vcCovN1 = 0.5;   // this cloud's own mid scale coverage noise, gives each cloud its own height

float vcWxHash(float d, float k) {
	float p = fract((d + k * 1013.0) * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vcWxInit() {
	vcWind     = vec2(frameTimeCounter * cloudWindSpeed, frameTimeCounter * cloudWindSpeed * 0.3);
	vcSizeSqrt = sqrt(cloudSize);

	float tw   = float(worldDay) + ticks / 24000.0 - 0.25;   // whole numbers at noon
	float day  = floor(tw);
	float u    = smoothstep(0.30, 0.70, fract(tw));          // changes between 13200ish and 22800ish
	#define vcWxState(k) mix(vcWxHash(day, k), vcWxHash(day + 1.0, k), u)

	float v    = cloudSkyVariety;
	float conv = smoothstep(0.35, 0.85, vcWxState(2.0)) * v;
	float tod  = fract(ticks / 24000.0);                      // 0 sunrise, 0.25 noon, 0.5 sunset
	// convective build up
	float aft  = smoothstep(0.08, 0.36, tod) * (1.0 - smoothstep(0.40, 0.56, tod));
	// daytime heating
	float heat = smoothstep(0.00, 0.30, tod) * (1.0 - smoothstep(0.45, 0.70, tod));

	vcWxCover  = (vcWxState(0.0) - 0.5) * 0.30 * v + conv * 0.10 * aft;
	vcWxBig    = (vcWxState(1.0) - 0.5) * 0.80 * v;
	vcWxTall   = conv * (0.12 + 0.18 * aft);
	vcWxThick  = 1.0 + conv * 0.20 * aft;
	// cloud base
	vcWxBase   = ((vcWxState(7.0) - 0.5) * 160.0 + (heat * 90.0 - 30.0)) * v;
	vcBase     = cloudBottom - cloudRainDrop * rainStrength - 40.0 * atmStorm + vcWxBase;   // storm clouds hang lower
	vcTopCu    = cloudCumulusTop - 90.0 * rainStrength + vcWxBase;
	vcCoverDrift = 0.10 * sin(frameTimeCounter * cloudEvolve * 0.006);

	float td = frameTimeCounter * cloudDynamics;
	vcDyn1 = vec2( 0.85, -0.53) * (td * 1.6);   // m/s relative to the 'main pattern'
	vcDyn2 = vec2(-0.60,  0.80) * (td * 3.0);
	vcRise = td * 1.2;                          // billows rise about 1 m/s
	#undef vcWxState
}

float vcNoise(vec2 uv) { return texture2D(noisetex, uv).x; }

// Billow remap
// 0 at a lobe core (v = 0.5), 1 in the crevices between lobes.
float vcBil(float v) { return abs(v * 2.0 - 1.0); }

vec2 vcScrollXZ(vec3 wpos) {
	return wpos.xz + vcWind;
}

vec2 vcEvolveWarp(vec2 p) {
	float t = frameTimeCounter * cloudEvolve;
	return vec2(sin(dot(p, vec2(0.6, 0.4)) * 0.0009 + t * 0.02),
	            cos(dot(p, vec2(-0.4, 0.6)) * 0.0009 + t * 0.02)) * 450.0;
}

float vcCoverage(vec2 p) {
	// cloudEvolve controls how fast cloud shapes shift/change with time, bad approach to this but good enough for now
	vec2 warp = vcEvolveWarp(p);
	vec2 q = p + warp;

	// destring! this swirl curls the stringy silhouette of the coverage noise into distinct rounded clouds
	float wf = 0.0032;
	q += vec2(-sin(q.x * wf + 1.3) * cos(q.y * wf + 4.7),
	           cos(q.x * wf + 1.3) * sin(q.y * wf + 4.7)) * (120.0 * cloudWarp);

	float freq = cloudScale / cloudSize;
	float n0 = vcNoise(q * freq);
	float n1 = vcNoise((q + vcDyn1) * (freq * 2.3) + 4.7);
	float n2 = vcNoise((q + vcDyn2) * (freq * 5.1) + 8.1);
	vcCovN1 = n1;
	float n = n0 * 0.6 + n1 * 0.3 + n2 * 0.1;
	float cover = mix(cloudCoverage + vcWxCover, 0.80, rainStrength) + vcCoverDrift;

	// occasional large clouds that tower because of the height coupling
	float broad  = vcNoise(q * (cloudScale * 0.18 / cloudSize) + 0.71);
	float bigLo  = mix(1.05, 0.30, clamp(cloudBigClouds + vcWxBig, 0.0, 1.0));
	float bigZone = smoothstep(bigLo, bigLo + 0.16, broad);

	float th = (0.5 - cover * 0.5) - bigZone * cloudBigMerge;
	float c = clamp((n - th) / max(1.0 - th, 0.001), 0.0, 1.0);

	float sep = mix(cloudSeparation, 0.55, rainStrength);
	if (sep != 1.0) c = pow(c, sep);   // skip the pow (exp2 + log2) at the default 1.0

	float gap = vcBil(n1) * 0.7 + vcBil(n2) * 0.3;
	c = clamp(c - gap * cloudPuff * (1.0 - bigZone) * (1.0 - rainStrength * 0.6), 0.0, 1.0);
	float region = vcNoise(p * (cloudScale * 0.06 / cloudSize) + 2.3);
	c *= smoothstep(0.2, 0.7, region);
	c *= mix(1.0, 0.55 + broad * 0.9, rainStrength * 0.8);
	return max(c, rainStrength * 0.42);
}

// Height development for a column, 0 short, 1 tall. call right after vcCoverage (uses vcCovN1)
float vcDevelopment(vec2 p, float coverage) {
	float hn = vcNoise(p * (cloudScale * cloudHeightFreq / cloudSize) + 11.7);
	float hb = cloudHeightBias - vcWxTall;
	float hz = smoothstep(hb - 0.20, hb + 0.20, hn);
	float hc = smoothstep(0.10, 0.55, coverage);
	return clamp(mix(hc, hz, 0.5) + (vcCovN1 - 0.5) * 0.9 * cloudSkyVariety, 0.0, 1.0);
}

float vcHeightFacFromDev(float dev) {
	return mix(1.0 - cloudHeightVar, 1.0 + cloudHeightVar, dev);
}

// Cloud shape over height, before the billow carve
float vcEnvelope(float coverage, float relH) {
	float up = max(relH - cloudBaseFlat, 0.0);
	float env = coverage * coverage * (cloudThickness * vcWxThick) - up * up * up * cloudTopFall;

	env *= smoothstep(0.0, cloudBaseFlat, relH);

	if (rainStrength > 0.001) {
		float slab = coverage
		           * smoothstep(0.00, 0.28, relH)
		           * (1.0 - smoothstep(0.55, 1.0, relH));
			  slab *= 0.7 + 0.6 * coverage;  
		env = mix(env, slab * 1.7, rainStrength * 0.70);
	}

	return env;
}

// map is centred on the camera and snapped to whole texels so it doesn't shimmer
vec2 vcMapOrigin() {
	return floor(cameraPosition.xz / cloudMapTexel) * cloudMapTexel
	     - 0.5 * cloudMapRes * cloudMapTexel;
}

#endif
