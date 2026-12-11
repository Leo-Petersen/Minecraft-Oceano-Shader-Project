#include "/lib/wxRain.glsl"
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
#define cloudBigClouds 0.55   // [0.00 0.25 0.40 0.55 0.65 0.70 0.85 1.00] bigger cloud masses
#define cloudBigMerge 0.08    // [0.00 0.04 0.08 0.10 0.18 0.26 0.34 0.45] big zone fill
// curl the stringy noise contours into distinct rounded clouds instead of long noodles, without this clouds are stupidly long connected strings
#define cloudWarp 1.0         // [0.0 0.5 0.75 1.0 1.4 1.8] destringing swirl strength

#define cloudPuff 0.55        // [0.00 0.10 0.20 0.30 0.40 0.50 0.55 0.60 0.70 0.80] gap depth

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
vec2  vcWindDir = vec2(0.958, 0.287);   // set in vcWxInit
float vcSizeSqrt = 1.0;

float vcWxCover = 0.0, vcWxBig = 0.0, vcWxTall = 0.0, vcWxThick = 1.0, vcWxBase = 0.0;
float vcCoverDrift = 0.0;
vec2  vcDyn1 = vec2(0.0), vcDyn2 = vec2(0.0);
float vcRise = 0.0;
float vcFlat = 0.0;   // 1 = flat morning or evening cloud
float vcCovN1 = 0.5;   // this cloud's own mid scale coverage noise, gives each cloud its own height

float vcWxHash(float d, float k) {
	float p = fract((d + k * 1013.0) * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

#if !defined NETHER && !defined END
#ifndef AM_SAMPLER_DECLARED
#define AM_SAMPLER_DECLARED
uniform sampler2D amSampler;   // am_img, written by prepare5.csh
#endif
#endif

#ifndef fogClearShowers
#define fogClearShowers 1.0
#endif
float vcGust = 1.0;   // wind speed multiplier
float vcShowerRainAmt = 0.0, vcShowerClearAmt = 0.0;   // set in vcWxInit

// Weather Front //
// rain band from prepare5.csh, field in wxFront.glsl
// vcWxAt = rain cloud at a place, 0 fair, 1 full rain
// vcFrontConst holds it when it is the same everywhere in sight, -1 while a band moves
#include "/lib/wxFront.glsl"
vec4  vcFront     = vec4(0.0, -1.0e6, 0.0, 0.0);   // lead edge, trail edge, strength, axis angle
vec3  vcFrontOld  = vec3(0.0, -1.0e6, 0.0);   // older band still leaving
vec2  vcFrontAxis = vec2(1.0, 0.0);   // downwind
float vcFrontConst = 0.0;
float vcFrontRayConst = -1.0;   // per cloud ray, set by vcFrontRay
float vcFrontWall  = 0.0;
float vcFrontBuild = 0.0;

float vcFrontPos(vec2 worldXZ) {
	return dot(worldXZ - cameraPosition.xz, vcFrontAxis) + wxFrontBend(worldXZ + vcWind, vcFrontAxis);
}

// one cloud ray, constant rain when it is wholly inside or outside the band
void vcFrontRay(float sA, float sB) {
	vcFrontRayConst = -1.0;
	if (vcFrontConst >= 0.0 || vcFrontOld.z > 0.001) return;
	float lo = min(sA, sB) - 2100.0 - 3000.0, hi = max(sA, sB) + 2100.0 + 3000.0;
	bool hasTrail = vcFront.y > -5.0e5;
	if (hi < vcFront.x - 2500.0 && (!hasTrail || lo > vcFront.y + 3000.0)) vcFrontRayConst = clamp(vcFront.z, 0.0, 1.0);
	else if (lo > vcFront.x + 2500.0 || (hasTrail && hi < vcFront.y - 3000.0)) vcFrontRayConst = 0.0;
}

float vcWxAt(vec2 worldXZ) {
	float c = (vcFrontRayConst >= 0.0) ? vcFrontRayConst : vcFrontConst;
	if (c >= 0.0) { vcFrontWall = 0.0; vcFrontBuild = 0.0; return c; }
	float s = vcFrontPos(worldXZ);
	vcFrontWall  = wxFrontWall(s, vcFront);
	vcFrontBuild = wxFrontBuild(s, vcFront);
	return wxFrontRain(s, vcFront, vcFrontOld);
}

// wxLocal = rain cloud there
float vcShowerCore(vec2 cm, float wxLocal) {
	float coreRain  = smoothstep(0.62, 0.82, cm.r) * smoothstep(0.30, 0.90, cm.g);
	float coreClear = smoothstep(0.55, 0.80, cm.r) * smoothstep(0.45, 0.85, cm.g);
	return min(max(coreRain * wxLocal, coreClear * vcShowerClearAmt * (1.0 - wxLocal)), 2.0);
}

bool vcWxReady = false;   // set once vcWxInit has run
void vcWxInit() {
	// wind, accumulated by prepare5.csh
	#if !defined NETHER && !defined END
	vec4 wxW = texelFetch(amSampler, ivec2(8, 0), 0);
	float windOff = (wxW.a > 0.5) ? wxW.b : frameTimeCounter * cloudWindSpeed;
	vcGust = (wxW.a > 0.5) ? max(wxW.g, 0.5) : 1.0;
	#else
	float windOff = frameTimeCounter * cloudWindSpeed;
	#endif
	vcWind     = vec2(windOff, windOff * 0.3);
	#if !defined NETHER && !defined END
	{
		// turning wind
		vec4 w9 = texelFetch(amSampler, ivec2(9, 0), 0);
		if (wxW.a > 0.5 && dot(w9.zw, w9.zw) > 0.5 && !any(isnan(w9))) { vcWind = w9.xy; vcWindDir = normalize(w9.zw); }
	}
	{
		// weather front
		vec4 f10 = texelFetch(amSampler, ivec2(10, 0), 0);
		vec4 f11 = texelFetch(amSampler, ivec2(11, 0), 0);
		if (f11.a > 0.5 && !any(isnan(f10)) && !any(isnan(f11))) {
			vcFront = f10; vcFrontOld = f11.xyz;
			vcFrontAxis = vec2(cos(f10.w), sin(f10.w));
			// constant when nothing moves within sight
			if (vcFrontOld.z <= 0.001) {
				if (vcFront.z <= 0.001) vcFrontConst = 0.0;
				else if (vcFront.y < -5.0e5 && vcFront.x > 60000.0) vcFrontConst = clamp(vcFront.z, 0.0, 1.0);
				else vcFrontConst = -1.0;
			} else vcFrontConst = -1.0;
		} else {
			vcFrontConst = clamp(wxRain, 0.0, 1.0);   // no state yet
		}
	}
	#else
	vcFrontConst = 0.0;
	#endif
	vcFrontRayConst = -1.0;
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
	// daily cycle, flat morning, cumulus building through the afternoon, collapsing in the evening
	{
		float dc       = cloudDailyCycle;
		float morningF = (tod < 0.5) ? 1.0 - smoothstep(0.02, 0.18, tod) : smoothstep(0.82, 1.0, tod);
		float aftF     = smoothstep(0.12, 0.38, tod) * (1.0 - smoothstep(0.46, 0.56, tod));
		float eveningF = smoothstep(0.44, 0.56, tod) * (1.0 - smoothstep(0.82, 0.95, tod));
		vcWxCover += dc * (0.07 * aftF - 0.06 * eveningF + 0.02 * morningF);
		vcWxTall  += dc * (0.12 * aftF - 0.10 * (eveningF + morningF));
		vcFlat     = dc * clamp(0.75 * morningF + 0.6 * eveningF, 0.0, 1.0) * (1.0 - clamp(wxRain, 0.0, 1.0));
		vcWxThick *= 1.0 + dc * (0.12 * aftF - 0.15 * vcFlat);
	}
	// cloud base
	vcWxBase   = ((vcWxState(7.0) - 0.5) * 160.0 + (heat * 90.0 - 30.0)) * v;
	vcBase     = cloudBottom - cloudRainDrop * wxRain - 40.0 * atmStorm + vcWxBase;   // storm clouds hang lower
	vcTopCu    = cloudCumulusTop - 90.0 * wxRain + vcWxBase;
	vcCoverDrift = 0.10 * sin(frameTimeCounter * cloudEvolve * 0.006);

	// showers, everywhere under heavy cloud in the weather, the biggest towers on dry days
	vcShowerRainAmt  = (vcFrontConst >= 0.0) ? vcFrontConst : clamp(max(vcFront.z, vcFrontOld.z), 0.0, 1.0);
	vcShowerClearAmt = 12.0 * fogClearShowers * mix(0.6, 1.0, smoothstep(0.05, 0.20, vcWxTall))
	                 * ((vcFrontConst >= 0.0) ? 1.0 - vcFrontConst : 1.0);

	float td = frameTimeCounter * cloudDynamics;
	vcDyn1 = vec2( 0.85, -0.53) * (td * 1.6);   // m/s relative to the 'main pattern'
	vcDyn2 = vec2(-0.60,  0.80) * (td * 3.0);
	vcRise = td * 1.2;                          // billows rise about 1 m/s
	#undef vcWxState
	vcWxReady = true;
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

float vcCovWall = 0.0;   // front's cloud wall here

float vcCoverage(vec2 p) {
	float wxLocal = vcWxAt(p - vcWind);   // p is in drifting cloud space
	// wall of tall cloud at the leading edge, more fair cloud around the band
	vcCovWall = vcFrontWall;
	float build = vcFrontBuild;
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
	float cover = mix(cloudCoverage + vcWxCover + build * 0.6, 0.80, wxLocal) + vcCoverDrift;

	// occasional large clouds that tower because of the height coupling
	float broad  = vcNoise(q * (cloudScale * 0.18 / cloudSize) + 0.71);
	float bigLo  = mix(1.05, 0.30, clamp(cloudBigClouds + vcWxBig, 0.0, 1.0));
	float bigZone = smoothstep(bigLo, bigLo + 0.16, broad);

	bigZone = max(bigZone, vcCovWall * 0.8);
	float th = (0.5 - cover * 0.5) - bigZone * cloudBigMerge - vcCovWall * 0.10;
	float c = clamp((n - th) / max(1.0 - th, 0.001), 0.0, 1.0);

	float sep = mix(cloudSeparation, 0.55, wxLocal);
	if (sep != 1.0) c = pow(c, sep);   // skip the pow (exp2 + log2) at the default 1.0

	float gap = vcBil(n1) * 0.7 + vcBil(n2) * 0.3;
	// flat cloud has smooth sheets
	c = clamp(c - gap * cloudPuff * (1.0 - bigZone) * (1.0 - wxLocal * 0.6) * (1.0 - 0.6 * vcFlat), 0.0, 1.0);
	// pockets, big regional and mid noise leave clear gaps between clusters
	float region = vcNoise(p * (cloudScale * 0.06 / cloudSize) + 2.3);
	float pocket = vcNoise(p * (cloudScale * 0.35 / cloudSize) + 5.9);
	c *= mix(smoothstep(0.32, 0.58, region * 0.55 + pocket * 0.45), 1.0, max(wxLocal, build * 0.8));
	c *= mix(1.0, 0.55 + broad * 0.9, wxLocal * 0.8);
	return max(c, wxLocal * 0.42);
}

// Height development for a column, 0 short, 1 tall. call right after vcCoverage (uses vcCovN1)
float vcDevelopment(vec2 p, float coverage) {
	float hn = vcNoise(p * (cloudScale * cloudHeightFreq / cloudSize) + 11.7);
	float hb = cloudHeightBias - vcWxTall;
	float hz = smoothstep(hb - 0.20, hb + 0.20, hn);
	float hc = smoothstep(0.10, 0.55, coverage);
	float dev = clamp(mix(hc, hz, 0.5) + (vcCovN1 - 0.5) * 0.9 * cloudSkyVariety, 0.0, 1.0);
	dev = mix(dev, dev * 0.35, vcFlat);   // morning and evening cloud stays low
	return clamp(dev + vcCovWall * 0.45, 0.0, 1.0);   // the front's wall towers
}

float vcHeightFacFromDev(float dev) {
	return mix(1.0 - cloudHeightVar, 1.0 + cloudHeightVar, dev);
}

// cloud shape over height
// wxLocal = rain cloud there, a flat thick slab
float vcEnvelope(float coverage, float relH, float wxLocal) {
	float up = max(relH - cloudBaseFlat, 0.0);
	float env = coverage * coverage * (cloudThickness * vcWxThick) - up * up * up * cloudTopFall;

	env *= smoothstep(0.0, cloudBaseFlat, relH);

	if (wxLocal > 0.001) {
		float slab = coverage
		           * smoothstep(0.00, 0.28, relH)
		           * (1.0 - smoothstep(0.55, 1.0, relH));
			  slab *= 0.7 + 0.6 * coverage;  
		env = mix(env, slab * 1.7, wxLocal * 0.70);
	}

	return env;
}

// map is centred on the camera and snapped to whole texels so it doesn't shimmer
vec2 vcMapOrigin() {
	return floor(cameraPosition.xz / cloudMapTexel) * cloudMapTexel
	     - 0.5 * cloudMapRes * cloudMapTexel;
}

#endif
