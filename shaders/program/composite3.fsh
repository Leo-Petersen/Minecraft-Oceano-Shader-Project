#include "/lib/wxRain.glsl"

#include "/lib/voxel_settings.glsl"

uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex6;
uniform sampler2D colortex3;
uniform sampler2D colortex4;
uniform sampler2D colortex5;
uniform sampler2D colortex9;
uniform sampler2D colortex10;
uniform sampler2D colortex11;
uniform sampler2D colortex12;
uniform sampler2D colortex13;
uniform sampler2D colortex15;  // sky-view LUT
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;
uniform sampler2D noisetex;

uniform sampler3D floodfillSampler;
uniform sampler3D floodfillSamplerCopy;


const float 	wetnessHalflife 			= 600; //[0 50 100 150 200 250 300 400 500 600 700 800 900 1000]
const float 	drynessHalflife 			= 200; //[0 50 100 150 200 250 300 400 500 600 700 800 900 1000]

/*
const int colortex1Format = RGBA16;
const int colortex5Format = RGBA32F;   // water normal from composite
const int colortex6Format = R11F_G11F_B10F;
*/

uniform mat4 gbufferProjection, gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferPreviousModelView;
uniform mat4 gbufferPreviousProjection;
uniform vec3 previousCameraPosition;

uniform ivec2 eyeBrightnessSmooth;

uniform float frameTime;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float viewWidth;
uniform float viewHeight;
uniform float far;
uniform float blindness;
uniform vec3 moonPosition;
uniform float darknessFactor;
uniform float wetness;
uniform float PI;

uniform int isEyeInWater;
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;
uniform int frameCounter;

uniform vec3 cameraPosition;
uniform vec3 skyColor;
uniform vec3 shadowLightPosition;
uniform vec3 sunPosition;

varying float dist;

varying vec2 texcoord;
varying vec3 viewVector;

#include "/lib/encode.glsl"

// This is here otherwise the setting will not show up in the user settings
#ifdef cloudReflections
#endif

vec3 viewNormal = normalize(decodeNormal(texture2D(colortex1, texcoord).st));
vec2 specularMap = texture2D(colortex1, texcoord).ba;
vec3 waterNormal = normalize(texture2D(colortex5, texcoord).stp * 2.0f - 1.0f);

float Depth = texture2D(depthtex0, texcoord).r;
float Depth1 = texture2D(depthtex1, texcoord).r;
float undergroundFix = clamp(mix(max(texture2D(colortex2, texcoord).t-2.0/16.0,0.0)*1.14285714286,1.0,clamp((eyeBrightnessSmooth.y/255.0-2.0/16.)*4.0,0.0,1.0)), 0.0, 1.0);

#define atmosphereSun

vec3 atmSunDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
vec3 atmMoonDir = normalize(mat3(gbufferModelViewInverse) * moonPosition);
vec3 atmSunTrue = normalize(mat3(gbufferModelViewInverse) * sunPosition);

#include "/lib/settings.glsl"
#ifdef materialReflections
// Rough reflection cone blur, only with Material Reflections
const bool colortex0MipmapEnabled = true;
#endif
#include "/lib/dh.glsl"
#include "/lib/time.glsl"
#include "/lib/atmosphereLUT.glsl"
#include "/lib/wxSky.glsl"
varying vec3 atmSunFrame;
vec3 atmSun = atmSunFrame;
varying vec3 atmAmbFrame;
varying vec3 atmCloudAmbFrame;
vec3 atmAmb = atmAmbFrame;
#include "/lib/lightCol.glsl"
#include "/lib/raytrace.glsl"
#include "/lib/labpbr.glsl"
#include "/lib/waterBump.glsl"
#define puddleReflection
#include "/lib/puddles.glsl"
#include "/lib/caveFog.glsl"
#include "/lib/waterMedium.glsl"
#if !defined NETHER && !defined END
#include "/lib/atmMedium.glsl"
#endif
#include "/lib/clouds.glsl"
#include "/lib/cloudShadow.glsl"
#if defined volumetricLight && !defined NETHER && !defined END
#define VOLFOG_UPSAMPLE
#include "/lib/volFog.glsl"
#endif
#include "/lib/dimensionSky.glsl"
#include "/lib/lightningFlash.glsl"
#include "/lib/nightSky.glsl"

// Cloud Reflection Dome //
// one bilinear lookup into what composite1 marched, instead of a march per water pixel
#if defined VolumetricClouds && defined cloudReflections && !defined NETHER && !defined END && cloudUpscale > 1
#define vcReflectDomeOn
vec3 vcReflectDome(vec3 baseReflSky, vec3 dir) {
	if (dir.y <= 0.0) return baseReflSky;
	vec2  f = (dir.xz / (1.0 + dir.y) * 0.5 + 0.5) * float(vcDomeRes) - 0.5;
	f = clamp(f, vec2(0.0), vec2(float(vcDomeRes - 1)));
	ivec2 b = ivec2(floor(f));
	vec2  w = f - vec2(b);
	ivec2 o = vcDomeOrigin();
	ivec2 m = ivec2(vcDomeRes - 1);
	vec4 c00 = texelFetch(colortex12, o + b, 0);
	vec4 c10 = texelFetch(colortex12, o + min(b + ivec2(1, 0), m), 0);
	vec4 c01 = texelFetch(colortex12, o + min(b + ivec2(0, 1), m), 0);
	vec4 c11 = texelFetch(colortex12, o + min(b + ivec2(1, 1), m), 0);
	vec4 c = mix(mix(c00, c10, w.x), mix(c01, c11, w.x), w.y);
	vcReflectTrans = c.a;
	return baseReflSky * c.a + c.rgb;
}
#endif

const vec3 voxelVolumeSize = vec3(voxelVolumeRes, voxelVolumeRes * 0.5, voxelVolumeRes);
vec3 worldToVoxelUV(vec3 wpos) {
    vec3 voxelPos = wpos + fract(cameraPosition) + voxelVolumeSize * 0.5;
    return voxelPos / voxelVolumeSize;
}

float sampleHeat(vec3 worldPos) {
    float jitter = vcBayer8(gl_FragCoord.xy);
    #ifdef TAA
        jitter = fract(jitter + float(frameCounter & 15) * 0.0625);
    #endif

    float H = 0.0;
    float wsum = 0.0;
    for (int i = 0; i < heatSteps; i++) {
        float ti = min((float(i) + jitter) / float(heatSteps - 1), 1.0);
        vec3  uv = worldToVoxelUV(worldPos * ti);
        if (any(lessThan(uv, vec3(0.0))) || any(greaterThan(uv, vec3(1.0)))) continue;

        float hs = ((frameCounter & 1) == 0) ? texture(floodfillSamplerCopy, uv).a
                                             : texture(floodfillSampler,     uv).a;
        H += hs;
        wsum += 1.0;
    }
    return (wsum > 0.0) ? H / wsum : 0.0;
}

// Bicubic Catmull Rom fetch. This preserves the higher frequencies across repeated
// reprojection so the cloud history stops eroding into a blurry mess while the camera moves

// a briefly covered sky pixel keeps its cloud history
const float cloudOccludeFrames = 20.0;

vec4 vcSampleCatmullRom(sampler2D tex, vec2 uv, vec2 texSize) {
	vec2 samplePos = uv * texSize;
	vec2 texPos1 = floor(samplePos - 0.5) + 0.5;
	vec2 f = samplePos - texPos1;

	vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
	vec2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
	vec2 w2 = f * (0.5 + f * (2.0 - 1.5 * f));
	vec2 w3 = f * f * (-0.5 + 0.5 * f);

	vec2 w12 = w1 + w2;
	vec2 offset12 = w2 / w12;

	vec2 texPos0  = (texPos1 - 1.0) / texSize;
	vec2 texPos3  = (texPos1 + 2.0) / texSize;
	vec2 texPos12 = (texPos1 + offset12) / texSize;

	// uv is buffer uv, taps clamp to the rendered region like clamp to edge
	vec4 s00 = texture2D(tex, rsClampBuf(vec2(texPos0.x,  texPos0.y)));
	vec4 s10 = texture2D(tex, rsClampBuf(vec2(texPos12.x, texPos0.y)));
	vec4 s20 = texture2D(tex, rsClampBuf(vec2(texPos3.x,  texPos0.y)));
	vec4 s01 = texture2D(tex, rsClampBuf(vec2(texPos0.x,  texPos12.y)));
	vec4 s11 = texture2D(tex, rsClampBuf(vec2(texPos12.x, texPos12.y)));
	vec4 s21 = texture2D(tex, rsClampBuf(vec2(texPos3.x,  texPos12.y)));
	vec4 s02 = texture2D(tex, rsClampBuf(vec2(texPos0.x,  texPos3.y)));
	vec4 s12 = texture2D(tex, rsClampBuf(vec2(texPos12.x, texPos3.y)));
	vec4 s22 = texture2D(tex, rsClampBuf(vec2(texPos3.x,  texPos3.y)));

	vec4 r = s00 * w0.x  * w0.y  + s10 * w12.x * w0.y  + s20 * w3.x * w0.y
	       + s01 * w0.x  * w12.y + s11 * w12.x * w12.y + s21 * w3.x * w12.y
	       + s02 * w0.x  * w3.y  + s12 * w12.x * w3.y  + s22 * w3.x * w3.y;

	vec4 mn = min(min(min(s00, s10), min(s20, s01)), min(min(s11, s21), min(min(s02, s12), s22)));
	vec4 mx = max(max(max(s00, s10), max(s20, s01)), max(max(s11, s21), max(max(s02, s12), s22)));
	return clamp(r, mn, mx);
}

#if defined END
	vec3 bhGlowInDir(vec3 rd) {
		vec3  core   = vec3(bhCenterX, BHCenterY, bhCenterZ);
		float D      = max(length(core - cameraPosition), 1.0);
		float facing = dot(rd, (core - cameraPosition) / D);
		if (facing <= 0.0) return vec3(0.0);
		float angBH  = acos(clamp(facing, -1.0, 1.0));
		float shadow = atan(bhRadius / D) * lensShadow;
		float ringC  = shadow * bhRingScale;
		float glow   = exp(-max(angBH - ringC, 0.0) / (shadow * 0.9)) * float(bhGlow);
		return vcDiskColor(diskRimIn) * glow;
	}
#endif

vec3 netherHaze(vec3 color, vec2 uv, float heat, float dist) {
	float t = frameTimeCounter * heatHazeSpeed;
	vec2  nUV = rsToScreen(uv) * heatHazeScale;   // uv is buffer uv, the wobble pattern stays in screen space
	vec2  riseScroll = vec2(t * 0.15, -t);
	float wx = vcNoise(nUV + riseScroll) - 0.5;
	float wy = vcNoise(nUV + riseScroll * 0.8 + 3.7) - 0.5;
	vec2  wobble = vec2(wx, wy);

	float amount = heat * clamp(dist / 24.0, 0.0, 0.6) * heatHazeStrength * 2;
	vec2  offset = rsToBuffer(wobble * amount * 0.01);

	return textureLod(colortex0, rsClampBuf(uv + offset), 0.0).rgb;
}

void main() {
	
	bool fromDH;
	vec4 viewPos = vec4(reconstructViewPos(texcoord, Depth, fromDH), 1.0);
	vec3 worldPos = mat3(gbufferModelViewInverse) * viewPos.xyz + gbufferModelViewInverse[3].xyz;

	// .st = lightMap, .p = material
	vec4 colortex2Data = texture2D(colortex2, texcoord);
	float material = colortex2Data.p;
	//float surfaceHeight = texture2D(colortex13, texcoord).g; // Height for puddle masking
	
	float iswater = float(material > 0.08 && material < 0.10);
	float isglass = float(material > 0.10 && material < 0.14 || material > 0.14 && material < 0.16);
	bool isHand = material > 0.96 && material < 0.98;
	vec2 lightMap = colortex2Data.st;
	float reflSkyAccess = clamp((lightMap.t - 2.0/16.0) * 1.14285714286, 0.0, 1.0);

	vec3 reflectedSun = texture2D(colortex6, texcoord).rgb;

	vec3 color = textureLod(colortex0, texcoord, 0.0).rgb;
	vec2  waterHG       = waveUnpackHeightGlow(texture2D(colortex5, texcoord).a);
	float waterHeight01 = waterHG.x;   // 0 trough, 0.5 calm, 1 crest
	float waterGlowFacing = waterHG.y;   // how much the wave faces the camera, for the crest glow
	float waterSunVis   = texture2D(colortex3, texcoord).r;   // sun visibility on the water, from composite
	// This is subpixel wave slope variance, it translates to reflection roughness,
	// i'm not going to calculate actual reflection roughness, this works
	float waveSlopeVar = length(fwidth(waterNormal));

	// The effective reflection roughness for water
	float reflRough = 0.0;
	// This is done so the sky reflection actually follow the surface, water looks flat otherwise
	vec3 reflNormalSurf = viewNormal;
	if (iswater > 0.5) {
		reflRough = clamp(waveSlopeVar * waveReflFilter, 0.0, 1.0);
		reflNormalSurf = normalize(mix(viewNormal, waterNormal, 1.0 - reflRough));
		// at grazing angles a wave can reflect the ray down into the water, the SSR then hits the
		// water itself (dark dotted rows), so flatten the normal until it points up a bit
		{
			vec3 vDir = normalize(viewPos.xyz);
			vec3 upV  = vec3(gbufferModelViewInverse[0].y, gbufferModelViewInverse[1].y, gbufferModelViewInverse[2].y);   // world up in view space
			for (int k = 0; k < 3; k++) {
				if (dot(reflect(vDir, reflNormalSurf), upV) > 0.03) break;
				reflNormalSurf = normalize(mix(reflNormalSurf, viewNormal, 0.5));
			}
		}
	}
	vec3 reflViewDir  = reflect(normalize(viewPos.xyz), reflNormalSurf);
	vec3 reflWorldDir = normalize(mat3(gbufferModelViewInverse) * reflViewDir);

	if (iswater > 0.5) {
		if (reflWorldDir.y < 0.0) reflWorldDir.y *= -0.25;
		reflWorldDir.y = mix(reflWorldDir.y, 0.13, smoothstep(0.10, 0.0, reflWorldDir.y));
		reflWorldDir = normalize(reflWorldDir);
	}

	vec3 reflectedskyBoxCol = vec3(0.0);
	#if defined NETHER || defined END
	// reflect the dimension's own sky instead of the overworld's
	if (!isSky(texcoord, Depth)) {
		reflectedskyBoxCol = dimensionSky(reflWorldDir, atmSunTrue);
	}
	#else
	if (!isSky(texcoord, Depth)) {
		atmSkyWx = wxSkyDir(reflWorldDir, cameraPosition);
		reflectedskyBoxCol = atmSky(colortex15, vec2(viewWidth, viewHeight), reflWorldDir, atmSunTrue);
		atmSkyWx = -1.0;
		reflectedskyBoxCol = atmSkyFinish(reflectedskyBoxCol, reflWorldDir, atmSunTrue, atmMoonDir);
		reflectedskyBoxCol += lightningSky(reflWorldDir);
	}
	#endif

	#if defined NETHER || defined END
		vec3 skyBoxCol = dimensionSky(normalize(mat3(gbufferModelViewInverse) * viewPos.xyz), atmSunTrue);
	#else
		vec3 skyBoxCol = texture2D(colortex9, texcoord).rgb;
	#endif

	// SSR jitter, step length varies +-25% per pixel and per frame
	#ifdef TAA
		rtJitter = 0.75 + 0.5 * fract(52.9829189 * fract(dot(gl_FragCoord.xy + 5.588238 * float(frameCounter & 63), vec2(0.06711056, 0.00583715))));
	#endif

	float vcDither = vcBayer8(gl_FragCoord.xy);
	#ifdef TAA
		vcDither = fract(vcDither + float(frameCounter & 15) * 0.0625);
	#endif

	//// Border Fog ////
	#ifdef BorderFog
	 #ifndef DISTANT_HORIZONS
		float effects = blindness + darknessFactor;
		float borderFog = clamp(pow(length(worldPos.xz) / fogFar, 14.0) * 0.7, 0.0, 1.0);
		//borderFog *= (1.0 - rainStrength);
     #endif
	#endif

	//// Heat Haze ////
	// per dimension toggles, #ifdef so Iris lists them in the menu
	#undef heatHazeOn
	#ifdef NETHER
		#ifdef netherHeatHaze
			#define heatHazeOn
		#endif
	#elif !defined END
		#ifdef overworldHeatHaze
			#define heatHazeOn
		#endif
	#endif
	#ifdef heatHazeOn
	if (isEyeInWater < 0.9 && Depth < 1.0 && !isHand) {
		float heat = sampleHeat(worldPos);
		float dist = length(viewPos.xyz);
		if (heat > 0.001) color = netherHaze(color, texcoord, heat, dist);
	}
	#endif

	// Water Refraction and Reflection //
	if (iswater == 1.0){
		vec3 viewDir = normalize(viewPos.xyz);
		float normalDotEye = max(dot(waterNormal, -viewDir), 0.0);

		float fogDepth2 = pow(length(worldPos.xz) / 18, 1.0);
			  fogDepth2 = clamp(1/exp(1.2 * fogDepth2), 0.0, 1.0);

		// float eta;
		// if (isEyeInWater > 0.5) {
		// 	eta = 1.333 / 1.0;  // Underwater looking out
		// } else if (isglass == 1.0) {
		// 	eta = 1.0 / 1.0;    // Glass (Should be 1.5, off for now, broken)
		// } else {
		// 	eta = 1.0 / 1.333;  // Water
		// }
					
		// Distortion vector
		float aspectRatio = viewWidth / viewHeight;
		float fovScale    = gbufferProjection[1][1] / 1.37;
		// was flipped previosuly, fixed
		vec2  distort     = (viewNormal.xy - waterNormal.xy);
		// less bend through thin water, the shore barely distorts
		float refrThick   = length(reconstructViewPosOpaque(texcoord, Depth1) - viewPos.xyz);
		distort *= clamp(refrThick * 0.4, 0.15, 1.0);
		distort *= vec2(1.0 / aspectRatio, 1.0) * fovScale / max(length(viewPos.xyz), 8.0);
		distort  = rsToBuffer(distort);   // screen uv offset to buffer uv

		vec2 newCoord = texcoord + distort;
		#ifdef RENDER_SCALED
		vec2 newCoordC = rsClampBuf(newCoord);
		#else
		vec2 newCoordC = clamp(newCoord, vec2(0.001), vec2(0.999));
		#endif

		float destMat   = texture2D(colortex2, newCoordC).p;
		float destWater = float(destMat > 0.08 && destMat < 0.10);

		vec2 refractCoord = (destWater > 0.5) ? newCoordC : texcoord;

		vec3 refractedColor;
		{
			refractedColor = textureLod(colortex0, refractCoord, 0.0).rgb;
			// Depth shading, darker troughs and lighter crests
			if (isEyeInWater < 0.5) {
				float hn = waterHeight01 * 2.0 - 1.0;   // -1 trough, 1 crest
				// / 0.829 so the calm level keeps its colour
				refractedColor *= mix(1.0, (0.62 + 0.38 * clamp(hn * 1.6 + 0.55, 0.0, 1.0)) / 0.829, float(waveDepthShading));
			}
		}

		float fresnel = pow(1.0 - normalDotEye, 5.0);
			  fresnel = mix(0.02, 1.0, fresnel);

		// Fresnel at Wave Steepness 1, decides which pixels get SSR and cloud reflections
		vec3  gateNPar  = viewNormal * dot(waterNormal, viewNormal);
		vec3  gateN     = normalize(gateNPar + (waterNormal - gateNPar) / max(waveSteepAt(length(viewPos.xyz)), 1.0));
		float gateFresnel = mix(0.02, 1.0, pow(1.0 - max(dot(gateN, -viewDir), 0.0), 5.0));

		// Cloud reflections
		vec3 reflSkyClouds = reflectedskyBoxCol;
		#if defined(VolumetricClouds) && defined(cloudReflections)
			// fade in over 0.08 to 0.13 instead of switching on at 0.10, that made a ring on the water
			if (isEyeInWater < 0.9 && gateFresnel > 0.08) {
				#ifdef vcReflectDomeOn
				reflSkyClouds = mix(reflectedskyBoxCol, vcReflectDome(reflectedskyBoxCol, reflWorldDir), smoothstep(0.08, 0.13, gateFresnel));
				#else
				reflSkyClouds = mix(reflectedskyBoxCol, vcReflectClouds(reflectedskyBoxCol, reflWorldDir, vcDither, atmSunTrue.y), smoothstep(0.08, 0.13, gateFresnel));
				#endif
			}
		#endif
		// reflected sky already has the overcast for its direction
		vec3 reflSky = reflSkyClouds * reflSkyAccess;

		vec4 waterreflection;
		vec2 reflHitUV = vec2(0.5);
		float reflHitDepth = -1.0;
		vec3 reflHitViewPos = vec3(0.0);

        // goes by the flat fresnel, the steep waves made it flicker on and off pixel by pixel up close
        // which costs as much as tracing all of them. Faces that reflect a lot still get traced
        float flatFresnel = mix(0.02, 1.0, pow(1.0 - clamp(dot(viewNormal, -normalize(viewPos.xyz)), 0.0, 1.0), 5.0));
        if (flatFresnel > 0.05 || gateFresnel > 0.2) {
            waterreflection = raytrace(reflSky, viewPos.xyz, reflNormalSurf, 6, reflHitUV, reflHitDepth, reflHitViewPos);
        } else {
            waterreflection = vec4(reflSky, 0.0);
        }

		vec3 reflectionCol = mix(reflSky, waterreflection.rgb, waterreflection.a);

			#if defined atmosphereFog && !defined NETHER && !defined END
				// reflected terrain seen through the air
				if (reflHitDepth >= 0.0 && waterreflection.a > 0.0) {
					vec3  reflPath  = mat3(gbufferModelViewInverse) * (reflHitViewPos - viewPos.xyz);
					float reflExtra = length(reflPath);
					vec3  reflDirW  = reflPath / max(reflExtra, 1e-4);
					float reflGate  = smoothstep(0.03, 0.55, float(eyeBrightnessSmooth.y) / 240.0);
					amSetup(colortex14, colortex15, vec2(viewWidth, viewHeight), atmSunTrue, atmSunDir, reflGate);
					amRaySetup(colortex15, vec2(viewWidth, viewHeight), reflDirW);
					vec3 trRefl;
					// air only, the mist put a grey film over reflections
					vec3 inRefl = amAerial(reflDirW, cameraPosition.y + worldPos.y, reflExtra, true, false, trRefl);
					vec3 hitFogged = waterreflection.rgb * trRefl + inRefl;
					reflectionCol = mix(reflSky, hitFogged, waterreflection.a);
				}
			#endif
			
			#ifdef BorderFog
				#ifndef DISTANT_HORIZONS
				// Fog the reflection by the distance to what it REFLECTS, not the water surface!!
				float reflBorderFog;
				if (reflHitDepth >= 0.0) {
					// Reflection hit, reconstruct the hit's world position and fog by its distance
					vec4 hClip  = vec4(reflHitUV, reflHitDepth, 1.0) * 2.0 - 1.0;
					vec4 hView  = gbufferProjectionInverse * hClip; hView /= hView.w;
					vec3 hWorld = mat3(gbufferModelViewInverse) * hView.xyz + gbufferModelViewInverse[3].xyz;
					reflBorderFog = clamp(pow(length(hWorld.xz) / fogFar, 14.0) * 0.7, 0.0, 0.5) * (1.0 - wxRain);
				} else {
					// Miss, reflecting the sky, which is already sky-colored (yay).
					// No border fog here, otherwise open water flattens to gray.
					reflBorderFog = 0.0;
				}
				vec3 reflFogSky = skyBoxCol * (1.0 - effects * 0.95);
				reflectionCol = mix(reflectionCol, reflFogSky, reflBorderFog);
				#endif
			#endif

		if (isEyeInWater < 0.5){
			color.rgb = mix(refractedColor, reflectionCol, fresnel);
			color.rgb += reflectedSun * vcReflectTrans * reflSkyAccess;
			// direct sun as the terrain gets it
			vec3 waterDirectSun = sunlightCol * lightStr * 11.0 * lightSwapFade * lowSunDirect * max(0.14, rainDirect)
			                    * waterSunVis * reflSkyAccess;

			// Crest Glow //
			// sunlight through the upper part of the waves, on the faces turned toward the camera. The water
			// in between stays clear
			{
				vec3  vDirW  = normalize(worldPos);
				vec2  dirH   = vDirW.xz / max(length(vDirW.xz), 1e-4);
				float VoL    = dot(vDirW, atmSunDir);
				// tight forward lobe, looking toward the sun through the waves
				float fwd    = pow(clamp(VoL, 0.0, 1.0), 4.0);
				// wide lobe, mostly gone with the sun behind you
				float wideL  = 0.5 + 0.5 * VoL;
				float wide   = 0.15 + 0.85 * wideL * wideL;
				float lowSun = 1.0 - 0.6 * clamp(atmSunDir.y, 0.0, 1.0);
				float NoVf   = clamp(-vDirW.y, 0.0, 1.0);
				// from low down you look through more of the crest
				float graze  = 0.35 + 0.65 * (1.0 - NoVf * NoVf);
				// facing the camera, in standard deviations from the smooth slope gbuffers_water writes. Wide ramp
				// so it fades in over the face instead of switching on
				float lean    = (waterGlowFacing - 0.5) * 8.0;
				float lowEdge = mix(0.0, -2.0, float(crestGlowCoverage));
				float lit     = smoothstep(lowEdge, lowEdge + 4.0, lean) * graze;
				// upper part of the wave only, facing alone lit faces right down into the troughs.
				// Same rendered height as the depth shading, 0..1 holds -4..4 standard deviations
				float hN      = (waterHeight01 * 2.0 - 1.0) * 4.0;
				float hLow    = mix(1.0, -1.0, float(crestGlowHeight));
				lit *= smoothstep(hLow, hLow + 1.2, hN);
				// the light needs some water to scatter in. Saturates within a block, a slower falloff
				// showed every step of the blocky floor
				float body   = 1.0 - exp(-refrThick * 3.0);
				// whatever the reflection doesn't take
				float flatF  = mix(0.02, 1.0, pow(1.0 - NoVf, 5.0));
				float transm = 1.0 - mix(flatF, fresnel, 0.5) * (1.0 - float(crestGlowFar));
				// waterDirectSun is what lit terrain gets before albedo, so 1.0 here is as bright as sunlit grass
				float sssAmt = lit * body * transm * (float(crestGlowSide) * wide + float(crestGlowSun) * fwd * lowSun);
				// faint parts go deeper blue-teal, the brightest reach the full colour, a flat colour looked painted on
				vec3  transmitCol = vec3(crestGlowR, crestGlowG, crestGlowB) / 255.0;
				vec3  glowCol = mix(transmitCol * vec3(0.35, 0.75, 1.25), transmitCol, smoothstep(0.1, 0.9, lit));
				// weaker in the morning, full reduction from sunrise to about 9am and back to full by noon.
				// Shifted so sunrise is 0 and sunset is 15000, evenings keep the full glow
				float dayT    = mod(float(worldTime) + 1500.0, 24000.0);
				float morning = dayT < 15000.0 ? 1.0 - smoothstep(4500.0, 7500.0, dayT) : 0.0;
				float timeAmt = mix(1.0, float(crestGlowMorning), morning);
				color.rgb += glowCol * waterDirectSun * sssAmt * float(waterSSSStrength) * timeAmt;
			}
		} else {
			color.rgb = refractedColor;

		}
	}

	// Glass Reflections //
	if (isglass == 1.0 && specularMap.r > 0.1) {
		float perceptualSmoothness = specularMap.r;
		float roughness = 1.0 - perceptualSmoothness;
		
		vec3 viewDir = normalize(viewPos.xyz);
		float NdotV = max(dot(viewNormal, -viewDir), 0.001);
		
		// Glass F0 ~0.04
		float fresnel = 0.04 + (1.0 - 0.04) * pow(1.0 - NdotV, 5.0);
		fresnel *= (1.0 - roughness * 0.5) * undergroundFix;
		
		// Calculate reflection 
		vec4 glassreflection = raytrace(reflectedskyBoxCol*lightMap.t, viewPos.xyz, viewNormal, 4);
		vec3 reflectionCol = mix(reflectedskyBoxCol*lightMap.t, glassreflection.rgb, glassreflection.a);
			#ifdef BorderFog
				#ifndef DISTANT_HORIZONS
				vec3 glassFogSky = skyBoxCol * (1.0 - effects * 0.95);
				reflectionCol = mix(reflectionCol, glassFogSky, borderFog);
				#endif
			#endif

		color.rgb = mix(color.rgb, reflectionCol, fresnel);
		
		// Sun specular
		color.rgb += reflectedSun;
	}

	#ifdef rainReflection
		#if !defined NETHER && !defined END
		float iswet = wetness * texelFetch(amSampler, ivec2(6, 0), 0).r;   // no puddles in dry or snowy biomes
		#else
		float iswet = wetness;
		#endif
		float isParticle = float(material == 0 || (material > 0.92 && material < 0.94)); // particles, beacon beams, lightning
		  #ifdef alwaysPuddles
	      iswet = 1.0;
		  #endif
		if (iswet > 0 && iswater != 1.0 && isglass != 1.0 && isParticle != 1.0 && Depth > 0.56 && !fromDH) {
			float distFactor = length(worldPos.xz) / 120.0;
				distFactor = pow(distFactor, 2.2);
				distFactor = exp(-1.2 * distFactor);
			vec2 puddleData = unpackPuddle(texture2D(colortex13, texcoord).g);
			color.rgb = puddles(color.rgb, worldPos, reflectedskyBoxCol, viewPos.xyz, lightMap, iswet, distFactor, puddleData.x, puddleData.y);
		}
	#endif
	

	//// PBR Reflections (opaque surfaces) ////
	// Split sum specular on top of the lit scene.
	// E = specular albedo, Lenv = SSR hit or environment.
	// dielectrics: color * (1 - E) + Lenv * E
	#ifdef materialReflections
		vec3 reflFlatN = normalize(cross(dFdx(viewPos.xyz), dFdy(viewPos.xyz)));
		// opaque surfaces only!!
		// finite check, NaN fails every comparison, so this also rejects NaN
		bool reflColorOk = all(lessThan(abs(color.rgb), vec3(1e20)));
		if (iswater < 0.5 && isglass < 0.5 && Depth < 1.0 && Depth >= Depth1 && material > 0.0
		    && (specularMap.r > 0.0 || specularMap.g > 0.0) && reflColorOk && isEyeInWater < 2) {

			#ifdef hardcodedMetals
			vec4 reflData    = texture2D(colortex4, texcoord);
			vec3 envMiss     = reflData.rgb;
			vec3 albedo      = unpackAlbedo(reflData.a);
			LabMaterial mat = decodeLabPBR(specularMap, albedo, lightMap.t, wetness);

			vec3  V   = -normalize(viewPos.xyz);
			vec3  N   = viewNormal;
			float NoV = max(dot(N, V), 1e-4);
			vec3  E   = specularAlbedo(mat, NoV);

			vec3  R      = specularDominantDir(N, reflect(-V, N), mat.roughness);

			#else
			// (Hardcoded Metals off)
			vec4 reflData    = texture2D(colortex4, texcoord);
			vec3 openAmbient = reflData.rgb;
			vec3 albedo      = unpackAlbedo(reflData.a);
			LabMaterial mat = decodeLabPBR(specularMap, albedo, lightMap.t, wetness);

			vec3  V   = -normalize(viewPos.xyz);
			vec3  N   = viewNormal;
			float NoV = max(dot(N, V), 1e-4);
			vec3  E   = specularAlbedo(mat, NoV);

			vec3  R      = specularDominantDir(N, reflect(-V, N), mat.roughness);
			vec3  RWorld = normalize(mat3(gbufferModelViewInverse) * R);
			vec3  Nw     = normalize(mat3(gbufferModelViewInverse) * N);
			float roughBlend = smoothstep(0.1, 0.7, mat.roughness);

			vec3 localRad = min(color.rgb / max(albedo, vec3(0.05)), vec3(16.0));
			vec3 envMiss  = localRad;
			#if !defined NETHER && !defined END
			{
				// Sky
				vec3 skyDir = normalize(vec3(RWorld.x, max(RWorld.y, 0.02), RWorld.z));
				atmSkyWx = wxSkyDir(skyDir, cameraPosition);
				vec3 skyR   = atmSky(colortex15, vec2(viewWidth, viewHeight), skyDir, atmSunTrue);
				atmSkyWx = -1.0;
				     skyR   = atmSkyFinish(skyR, skyDir, atmSunTrue, atmMoonDir);
				vec3 skyAvg = mix(atmAmb, skyR, wxRain);
					 skyAvg *= clamp(openAmbient / max(skyAvg, vec3(1e-4)), vec3(0.02), vec3(20.0));

				vec3 groundRad = reflGroundAlbedo * (sunlightCol * sunlightCol * max(atmSunDir.y, 0.0) / PI
				                                       * lightStr * 11.0 * transitionFade * max(0.14, rainDirect)
				                                       + skyAvg);

				vec3 envSmooth = mix(groundRad, skyR,   smoothstep(-0.08, 0.08, RWorld.y));
				vec3 envRough  = mix(groundRad, skyAvg, clamp(0.5 + 0.5 * Nw.y, 0.0, 1.0));
				vec3 envOpen   = mix(envSmooth, envRough, roughBlend);

				envMiss = mix(localRad, envOpen, reflSkyAccess * reflSkyAccess);
			}
			#endif

			#endif

			vec3  Lenv = envMiss;
			float ssrW = 0.0;
			if (mat.alpha < ssrMaxAlpha && !isHand) {
				vec3  H = normalize(V + R);
				vec2  hitUV; float hitDepth; vec3 hitViewPos;
				vec4  ssr = raytrace(envMiss, viewPos.xyz, H, 4.0, hitUV, hitDepth, hitViewPos);

				// Hit validation
				vec3  flatN   = reflFlatN;
				if (dot(flatN, V) < 0.0) flatN = -flatN;
				vec3  toHit   = hitViewPos - viewPos.xyz;
				float minDist = max(0.1, 0.01 * length(viewPos.xyz));
				bool validHit = hitDepth >= 0.0 && dot(toHit, flatN) > minDist;
				if (validHit) {
					vec3 hitN = normalize(decodeNormal(texture2D(colortex1, rsScreenTap(hitUV)).st));   // hitUV is screen uv
					validHit  = dot(hitN, normalize(toHit)) < -0.05;
				}
				if (validHit) {
					float rayLen   = length(toHit);
					float coneTan  = mat.alpha * reflConeScale;
					// in rendered pixels, that's what the mips of colortex0 are made of
					#ifdef RENDER_SCALED
					float renderHeight = rsSize.y;
					#else
					float renderHeight = viewHeight;
					#endif
					float radiusPx = coneTan * rayLen / max(-hitViewPos.z, 0.05)
					               * gbufferProjection[1][1] * 0.5 * renderHeight;
					float lod = clamp(log2(max(radiusPx, 1.0)), 0.0, 4.0);
					vec3 hitCol = textureLod(colortex0, rsLodTap(hitUV, lod), lod).rgb;
					// a non finite hit pixel counts as a miss instead of turning this pixel black, fixes flashing artifacts at time 6000
					if (!all(lessThan(abs(hitCol), vec3(1e20)))) { hitCol = envMiss; ssr.a = 0.0; }

					ssrW = ssr.a * (1.0 - smoothstep(ssrMaxAlpha * 0.6, ssrMaxAlpha, mat.alpha));
					// confidence fades
					ssrW *= 1.0 - smoothstep(0.35, 0.85, dot(R, V));
					ssrW *= smoothstep(minDist, minDist + 0.15, dot(toHit, flatN));
					Lenv = mix(envMiss, hitCol, ssrW);
				}
			}

			vec3 dielectric = color.rgb * (1.0 - E) + Lenv * E;
			// Metals, deferred already removed their diffuse
			#ifdef hardcodedMetals
			vec3 metal      = color.rgb + (Lenv - envMiss) * E;
			#else
			// original
			float metalKeep = max(1.0 - dot(E, vec3(0.2126, 0.7152, 0.0722)), 0.0);
			vec3 metal      = color.rgb * metalKeep + Lenv * E;
			#endif
			vec3 reflected = max(mat.metalness > 0.0 ? mix(dielectric, metal, mat.metalness) : dielectric, 0.0);
			float reflVisibility = (isEyeInWater == 1) ? 1.0 - underwaterFogDensity(length(viewPos.xyz)) : 1.0;
			color.rgb = mix(color.rgb, reflected, reflVisibility);

		}
	#endif

	//// Nether / End Fog ////
	#if defined END && defined atmosphereFog
		if (isEyeInWater < 0.9 && !isSky(texcoord, Depth)) {
			const vec3  endFogColor   = vec3(0.075, 0.045, 0.130) * 1.55;
			const float endFogDensity = 0.0008;
			float dist = length(worldPos.xz);
			float fog  = 1.0 - exp(-dist * endFogDensity);
			#ifdef VolumetricClouds
				vec3 fogCol = endFogColor + bhGlowInDir(normalize(worldPos));
			#else
				vec3 fogCol = endFogColor;
			#endif
			color.rgb  = mix(color.rgb, fogCol, fog);
		}
	#endif
	#if defined NETHER && defined atmosphereFog
		if (isEyeInWater < 0.9) {
			const vec3  netherFogColor   = vec3(0.22, 0.06, 0.04);
			const float netherFogDensity = 0.03;
			float dist = length(worldPos.xz);
			float fog  = 1.0 - exp(-dist * netherFogDensity);
			fog = clamp(fog * 1.03, 0.0, 1.0);
			color.rgb  = mix(color.rgb, netherFogColor, fog);
		}
	#endif

	//// Volumetric Clouds ////
	vec4 cloudAccum   = vec4(0.0, 0.0, 0.0, 1.0);
	vec4 cloudDataOut = vec4(1e6, 0.0, 0.0, 0.0);   // .x apparent dist, .y age
	#ifdef VolumetricClouds
	{
		const int UP   = cloudUpscale;
		const int area = cloudUpscale * cloudUpscale;

		#ifdef RENDER_SCALED
		ivec2 corner = ivec2(floor(rsSize / float(UP)));   // same corner composite1 marched into
		#else
		ivec2 corner = ivec2(floor(vec2(viewWidth, viewHeight) / float(UP)));
		#endif
		ivec2 dst = ivec2(gl_FragCoord.xy);
		ivec2 src = clamp(dst / UP, ivec2(0), corner - 1);     // corner low res texel

		vec4  current   = texelFetch(colortex12, src, 0);      // fresh color+transmittancve
		float freshDist = texelFetch(colortex10, src, 0).b;    // fresh apparent dist

	  if (!isSky(texcoord, Depth)) {
		#if defined NETHER || defined END
			float terrainDist = length(viewPos.xyz);

			vec4 sm = vec4(0.0); float wsum = 0.0;
			for (int oy = -1; oy <= 1; oy++)
			for (int ox = -1; ox <= 1; ox++) {
				ivec2 s2 = clamp(src + ivec2(ox, oy), ivec2(0), corner - 1);
				float fd  = texelFetch(colortex10, s2, 0).b;
				float inF = 1.0 - smoothstep(-8.0, 8.0, fd - terrainDist); // 0 if behind terrain
				float w   = ((ox == 0 && oy == 0) ? 2.0 : 1.0) * inF;
				sm += texelFetch(colortex12, s2, 0) * w; wsum += w;
			}
			sm = (wsum > 0.0) ? sm / wsum : vec4(0.0, 0.0, 0.0, 1.0);

			cloudAccum   = current;
			cloudDataOut = vec4(freshDist, 0.0, 0.0, 0.0);

			if (isEyeInWater < 0.9) {
				float inFront = 1.0 - smoothstep(-8.0, 8.0, freshDist - terrainDist);

				float ca = clamp((sm.a - 0.05) / 0.95, 0.0, 1.0);
				ca = mix(1.0, ca, inFront);
				color.rgb = color.rgb * ca + sm.rgb * inFront;
			}
		#else
			vec4  prevData = texelFetch(colortex10, dst, 0);
			float prevAge  = mod(prevData.g, 64.0);
			float occluded = floor(prevData.g / 64.0);
			if (prevAge >= 0.5 && occluded < cloudOccludeFrames) {
				cloudAccum   = texelFetch(colortex11, dst, 0);
				cloudDataOut = vec4(prevData.r, prevAge + 64.0 * (occluded + 1.0), 0.0, 0.0);
			} else {
				cloudAccum   = current;
				cloudDataOut = vec4(freshDist, 0.0, 0.0, 0.0);
			}
		#endif
	  } else {
		vec3 worldDir = normalize(mat3(gbufferModelViewInverse) * viewPos.xyz);

		// fresh vs last frame's history at this pixel
		vec4  hd0     = texture2D(colortex10, texcoord);
		float closest = min(freshDist, hd0.r);

		// Reproject at the cloud's real distance
		vec3 rp = vcReprojectCloudAt(worldDir, closest, frameTime,
		            gbufferPreviousModelView, gbufferPreviousProjection,
		            previousCameraPosition);
		vec2 prevUV = rp.xy;              // screen uv
		vec2 prevBuf = rsToBuffer(prevUV); // where it sits in the history buffers

		vec4 history     = vcSampleCatmullRom(colortex11, prevBuf, vec2(viewWidth, viewHeight));
		vec4 historyData = texture2D(colortex10,  rsClampBuf(prevBuf));

		// Terrain edge disocclusion
		vec2  hSize = vec2(viewWidth, viewHeight);
		#ifdef RENDER_SCALED
		ivec2 hMax  = ivec2(rsSize) - 1;
		#else
		ivec2 hMax  = ivec2(hSize) - 1;
		#endif
		ivec2 hBase = ivec2(floor(prevBuf * hSize - 0.5));
		float ageMin = min(
			min(mod(texelFetch(colortex10, clamp(hBase + ivec2(0,0), ivec2(0), hMax), 0).g, 64.0),
			    mod(texelFetch(colortex10, clamp(hBase + ivec2(1,0), ivec2(0), hMax), 0).g, 64.0)),
			min(mod(texelFetch(colortex10, clamp(hBase + ivec2(0,1), ivec2(0), hMax), 0).g, 64.0),
			    mod(texelFetch(colortex10, clamp(hBase + ivec2(1,1), ivec2(0), hMax), 0).g, 64.0)));
		bool historyWasSky = ageMin >= 0.5 && !any(isnan(historyData));
		bool disocclusion = rp.z < 0.5 || any(isnan(history)) || any(isinf(history)) || !historyWasSky;

		bool marchedHere = texelFetch(colortex10, src, 0).a >= 0.5;
		bool borrowed = false;
		if (disocclusion && !marchedHere) {
			for (int r = 1; r <= 2 && !borrowed; r++)
			for (int oy = -r; oy <= r && !borrowed; oy++)
			for (int ox = -r; ox <= r && !borrowed; ox++) {
				if (max(abs(ox), abs(oy)) != r) continue;   // walk one ring at a time, nearest first
				ivec2 s2 = clamp(src + ivec2(ox, oy), ivec2(0), corner - 1);
				if (texelFetch(colortex10, s2, 0).a >= 0.5) {
					current   = texelFetch(colortex12, s2, 0);
					freshDist = texelFetch(colortex10, s2, 0).b;
					borrowed  = true;
				}
			}
		}

		// Velocity gated neighbourhood clamp
		float uvVel = length(prevUV - rsToScreen(texcoord)) * max(viewWidth, viewHeight);   // screen pixels moved
		float velFactor = uvVel / (uvVel + 2.0);
		#if defined NETHER
		{
		#else
		if (velFactor > 0.02) {
		#endif
			vec4 e1 = current;	// centre fresh sample
			vec4 b1 = texelFetch(colortex12, clamp(src + ivec2( 0,-1), ivec2(0), corner - 1), 0);
			vec4 d1 = texelFetch(colortex12, clamp(src + ivec2(-1, 0), ivec2(0), corner - 1), 0);
			vec4 f1 = texelFetch(colortex12, clamp(src + ivec2( 1, 0), ivec2(0), corner - 1), 0);
			vec4 h1 = texelFetch(colortex12, clamp(src + ivec2( 0, 1), ivec2(0), corner - 1), 0);
			vec4 a1 = texelFetch(colortex12, clamp(src + ivec2(-1,-1), ivec2(0), corner - 1), 0);
			vec4 c1 = texelFetch(colortex12, clamp(src + ivec2( 1,-1), ivec2(0), corner - 1), 0);
			vec4 g1 = texelFetch(colortex12, clamp(src + ivec2(-1, 1), ivec2(0), corner - 1), 0);
			vec4 i1 = texelFetch(colortex12, clamp(src + ivec2( 1, 1), ivec2(0), corner - 1), 0);
			vec4 lo = min(min(min(b1,d1), min(e1,f1)), h1);
			lo = 0.5 * (lo + min(min(min(lo,a1), min(c1,g1)), i1));
			vec4 hi = max(max(max(b1,d1), max(e1,f1)), h1);
			hi = 0.5 * (hi + max(max(max(hi,a1), max(c1,g1)), i1));
			#if defined NETHER
				history = mix(history, clamp(history, lo, hi), max(velFactor, 0.75));
			#else
				history = mix(history, clamp(history, lo, hi), velFactor);
			#endif
		}

		// This version of the velocity gated neighbourhood clamp is more aggressive and removes the 'tails' behind clouds, 
		// BUT it can cause obvious pixelation in the clouds even at slow wind speeds... unused for now
		// // Neighbourhood AABB clip
		// float uvVel = length(prevUV - texcoord) * max(viewWidth, viewHeight);
		// {
		// 	vec4 e1 = current;	// centre fresh sample
		// 	vec4 b1 = texelFetch(colortex12, src + ivec2( 0,-1), 0);
		// 	vec4 d1 = texelFetch(colortex12, src + ivec2(-1, 0), 0);
		// 	vec4 f1 = texelFetch(colortex12, src + ivec2( 1, 0), 0);
		// 	vec4 h1 = texelFetch(colortex12, src + ivec2( 0, 1), 0);
		// 	vec4 a1 = texelFetch(colortex12, src + ivec2(-1,-1), 0);
		// 	vec4 c1 = texelFetch(colortex12, src + ivec2( 1,-1), 0);
		// 	vec4 g1 = texelFetch(colortex12, src + ivec2(-1, 1), 0);
		// 	vec4 i1 = texelFetch(colortex12, src + ivec2( 1, 1), 0);
		// 	vec4 lo = min(min(min(b1,d1), min(e1,f1)), h1);
		// 	lo = 0.5 * (lo + min(min(min(lo,a1), min(c1,g1)), i1));
		// 	vec4 hi = max(max(max(b1,d1), max(e1,f1)), h1);
		// 	hi = 0.5 * (hi + max(max(max(hi,a1), max(c1,g1)), i1));
		// 	// Proportional padding
		// 	vec4 pad = (hi - lo) * 0.25 + 1e-4;
		// 	history = clamp(history, lo - pad, hi + pad);
		// }

		// Checkerboard
		ivec2 off0 = dst - src * UP;
		bool freshHere = (off0 == vcCheckerOffset(frameCounter % area));
		if (!freshHere && !disocclusion) {
			current   = history;
			freshDist = min(freshDist, historyData.x);
		}

		// Age weighted blend
		float age = ageMin * float(!disocclusion);
		float historyWeight = 1.0 - 1.0 / max(age - float(area), 1.0);
			  historyWeight = min(historyWeight, mix(0.97, 0.80, clamp(uvVel / 8.0, 0.0, 1.0)));

		cloudAccum     = max(mix(current, history, historyWeight), 0.0);
		cloudDataOut.r = mix(freshDist, historyData.x, historyWeight);
		// A freshly disoccluded pixel only starts aging once it has a real sample
		bool validNow = !disocclusion || marchedHere || borrowed;
		cloudDataOut.g = validNow ? min(age + 1.0, float(cloudAccumLimit)) : 0.0;

		if (isEyeInWater < 0.9) {
			float ca = clamp((cloudAccum.a - 0.05) / 0.95, 0.0, 1.0);
			#if !defined NETHER && !defined END
			float rainCov = texture2D(colortex13, texcoord).a;
			if (rainCov > 0.002) {
				// stars and nebula have to be in here too, otherwise they end up in rainCol and show through the clouds
				vec3 skyDir = normalize(worldPos);   // same direction composite1 drew them with
				vec3 skyEst = (skyBoxCol + overworldNightSky(skyDir) + lightningSky(worldDir)) * (1.0 - (blindness + darknessFactor) * 0.95);
				vec3 rainCol = max(color.rgb - skyEst * (1.0 - rainCov), 0.0);
				color.rgb = (skyEst * ca + cloudAccum.rgb) * (1.0 - rainCov) + rainCol;
			} else
			#endif
			color.rgb = color.rgb * ca + cloudAccum.rgb;
			// clouds light up from inside during lightning
			color.rgb += lightningSky(worldDir) * (1.0 - ca) * 1.5;
		}
	  }
	}
	#endif

	//// Atmosphere + Volumetric Fog ////
	// air, haze and mist after clouds and reflections, closed form without Volumetric Light
	#if !defined NETHER && !defined END
		if (isEyeInWater == 0 && !isHand) {
			bool skyPx = isSky(texcoord, Depth);
			#ifdef volumetricLight
				vec4 fogS, fogT;
				volFogFetch(gl_FragCoord.xy, fogS, fogT);
				// shadowed air dims the sky behind the clouds
				float skyDim = 1.0;
				if (skyPx) {
					float cloudCover = 1.0 - clamp(cloudAccum.a, 0.0, 1.0);
					skyDim = mix(fogT.a, 1.0, cloudCover);
				}
				color.rgb = max(color.rgb * fogT.rgb * skyDim + fogS.rgb, 0.0);
			#elif defined atmosphereFog
			{
				vec3  rdW    = normalize(mat3(gbufferModelViewInverse) * viewPos.xyz);
				float skyGate = smoothstep(0.03, 0.55, float(eyeBrightnessSmooth.y) / 240.0);
				amSetup(colortex14, colortex15, vec2(viewWidth, viewHeight), atmSunTrue, atmSunDir, skyGate);
				amRaySetup(colortex15, vec2(viewWidth, viewHeight), rdW);
				float camY = cameraPosition.y + gbufferModelViewInverse[3].y;
				vec3 apT, apS;
				if (!skyPx) {
					apS = amAerial(rdW, camY, length(viewPos.xyz), true, true, apT);
				} else {
					// only the mist below the cloud base
					float base = 300.0 + float(cloudAltitude);
					float d    = (camY < base && rdW.y > 0.0) ? min((base - camY) / rdW.y, amSkyMaxDist) : amSkyMaxDist;
					apS = amAerial(rdW, camY, d, false, true, apT);
				}
				color.rgb = color.rgb * apT + apS;
			}
			#endif
		}
	#endif

	//// Lightning ////
	#ifdef lightningFlashFx
		if (!isSky(texcoord, Depth) && isEyeInWater < 0.9 && !isHand) {
			color.rgb += lightningAirLight(length(worldPos));
		}
	#endif

	#ifdef caveFog
		if (!isSky(texcoord, Depth) && isEyeInWater < 0.9 && !isHand) {
			float heldLight = max(float(heldBlockLightValue), float(heldBlockLightValue2));
			float eyeOutdoors = clamp((eyeBrightnessSmooth.y / 255.0 - 2.0 / 16.0) * 4.0, 0.0, 1.0);
			color.rgb = CaveFog(color.rgb, worldPos, colortex2Data.t, heldLight, 0.5 * (1.0 - eyeOutdoors), colortex2Data.s);
		}
	#endif

	//// Border Fog ////
	#ifdef BorderFog
		#ifndef DISTANT_HORIZONS
		if (!isSky(texcoord, Depth) && isEyeInWater < 0.9) {
			vec3 fogSky = skyBoxCol * (1.0 - effects * 0.95);
			color.rgb = mix(color.rgb, fogSky, borderFog);
		}
		#endif
	#endif

#ifdef VolumetricClouds
/* RENDERTARGETS: 0,11,10 */
	gl_FragData[0] = vec4(color, 1.0);
	gl_FragData[1] = cloudAccum;
	gl_FragData[2] = cloudDataOut;
#else
/* RENDERTARGETS: 0 */
	gl_FragData[0] = vec4(color, 1.0);
#endif

}
