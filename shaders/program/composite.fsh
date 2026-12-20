#include "/lib/wxRain.glsl"

#include "/lib/settings.glsl"

uniform mat4 gbufferProjection, gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferModelView;

uniform ivec2 eyeBrightnessSmooth;

uniform sampler2D colortex0; //.rgb = color
uniform sampler2D colortex1; //.st = viewNormal
uniform sampler2D colortex2; //.s = torchLightMap, .t = skyLightMap, .p = material
uniform sampler2D colortex3;
uniform sampler2D colortex5; 
uniform sampler2D colortex9; 
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;
uniform sampler2DShadow shadowtex1;
uniform sampler2D shadowcolor1;   // r = water tag, g = its shadow depth (shadow.fsh)
uniform sampler2D noisetex;

uniform mat4 shadowModelView;
uniform mat4 shadowProjection;

uniform int frameCounter;
uniform int isEyeInWater;

uniform float far;
uniform float near;
uniform float eyeAltitude;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float nightVision;
uniform float darknessLightFactor;
uniform float PI;

uniform vec3 skyColor;
uniform vec3 cameraPosition;
uniform vec3 shadowLightPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform sampler2D colortex15;   // sky-view LUT
uniform float viewWidth;
uniform float viewHeight;

varying vec2 texcoord;

varying vec3 viewVector;

/*
const int colortex7Format = RGBA16F;
const int  colortex8Format = RGBA16F;
const int colortex9Format = R11F_G11F_B10F;
const int colortex14Format = RGBA16F;
const int colortex15Format = RGBA16F;
const bool colortex7Clear = false;
const bool colortex8Clear  = false;
const bool colortex14Clear = false;
const bool colortex15Clear = false;
*/

float Depth = texture2D(depthtex0, texcoord).r;
float Depth1 = texture2D(depthtex1, texcoord).r;
vec2 lightMap = texture2D(colortex2, texcoord).st;
float rawSkyLightMap = lightMap.t;

#include "/lib/encode.glsl"

float undergroundFix = clamp(mix(max(rawSkyLightMap-2.0/16.0,0.0)*1.14285714286,1.0,clamp((eyeBrightnessSmooth.y/255.0-2.0/16.)*4.0,0.0,1.0)), 0.0, 1.0);
vec3 viewNormal = normalize(decodeNormal(texture2D(colortex1, texcoord).st));
vec4 colortex5Data = texture2D(colortex5, texcoord);
vec3 waterNormal = normalize(colortex5Data.rgb * 2.0 - 1.0);
float Diffuse = max(0.0, dot(viewNormal, shadowLightPosition * 0.01)); 

////#includes////
#include "/lib/dh.glsl"
#include "/lib/time.glsl"
#include "/lib/atmosphereLUT.glsl"
#include "/lib/wxSky.glsl"
vec3 atmSunDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
vec3 atmSunTrue = normalize(mat3(gbufferModelViewInverse) * sunPosition);
varying vec3 atmSunFrame;
vec3 atmSun = atmSunFrame;
varying vec3 atmAmbFrame;
vec3 atmAmb = atmAmbFrame;
#define atmosphereSun
#include "/lib/lightCol.glsl"
#include "/lib/waterShadow.glsl"
#include "/lib/waterBump.glsl"
#include "/lib/waterWaves.glsl"
#define CAUSTICS_FLOOR
#include "/lib/caustics.glsl"
#include "/lib/fog.glsl"
#include "/lib/waterFog.glsl"
#include "/lib/cloudShadow.glsl"
#ifdef volumetricLight
#define VOLFOG_COMPOSITE
#include "/lib/volFog.glsl"
#endif

void main() {
	////Setup world spaces////
	bool fromDH;
	vec4 viewPos = vec4(reconstructViewPos(texcoord, Depth, fromDH), 1.0);
	vec3 worldPos = mat3(gbufferModelViewInverse) * viewPos.xyz + gbufferModelViewInverse[3].xyz;

	vec4 screenPos1 = vec4(rsToScreen(texcoord), Depth1, 1.0);   // texcoord is buffer uv
    vec4 viewPos1 = gbufferProjectionInverse * (screenPos1 * 2.0 - 1.0);
    viewPos1 /= viewPos1.w;
    vec3 worldPos1 = mat3(gbufferModelViewInverse) * viewPos1.xyz 
                   + gbufferModelViewInverse[3].xyz;

	////Materials////
	float material = texture2D(colortex2, texcoord).p;
	float iswater = float(material > 0.08 && material < 0.10);
	float isglass = float(material > 0.10 && material < 0.12 || material > 0.14 && material < 0.16);
	float isslime = float(material > 0.12 && material < 0.14);

	////Water Waves////
	// the top of the water gets its wave normal here now, thanks jbritian
	vec4 waveOut = colortex5Data;
	if (iswater == 1.0 && waterWaveDeferred(colortex5Data.rgb)) {
		vec3 worldDirW = normalize(mat3(gbufferModelViewInverse) * viewPos.xyz);
		float faceUp   = (mat3(gbufferModelViewInverse) * viewNormal).y;
		vec3  waveNW; float waveH01, waveGlowF;
		waterWaveNormal(worldPos + cameraPosition, length(viewPos.xyz), worldDirW, faceUp, gl_FragCoord.xy,
		                waveNW, waveH01, waveGlowF);
		waterNormal = normalize(mat3(gbufferModelView) * waveNW);
		waveOut = vec4(waterNormal * 0.5 + 0.5, wavePackHeightGlow(waveH01, waveGlowF));
	}

	////WaterShadow////
	float ShadowVisibility = 1.0;
	if (iswater == 1.0 || isglass == 1.0 || isslime == 1.0){
		  ShadowVisibility = shadowSample(worldPos).r * transitionFade;
		#ifdef realCloudShadows
		  // clouds shade the sun reflection
		  ShadowVisibility *= vcCloudShadow(worldPos + cameraPosition, normalize(mat3(gbufferModelViewInverse) * shadowLightPosition), 2);
		#endif
	}

	////Calculate sun////
    float sunDist = 1.0/distance(normalize(viewPos.xyz), shadowLightPosition * 0.01);

	//Atmo time factor/
	float atmoStr = 0.06 * (time[0]) +  
					0.0 * (time[1]) +
					0.0 * (time[2]) + 
					0.0 * (time[3]) + 
					0.06 * (time[4]) + 
					0.3 * (time[5]);

	//Main sun//
    vec3 mainSun = pow(sunDist*0.02, 5.2) * sunCol;
		 mainSun = 1.0 - exp( -mainSun );
		 mainSun *= (1- wxRain);
		 mainSun *= 12.0;
	//Sun Glare//
    vec3 sunGlare = pow(sunDist*0.07, 1.8) * sunCol;
		 sunGlare = 1.0 - exp( -sunGlare ); 
		 sunGlare *= (1-wxRain * 0.35);
		 sunGlare *= 2.0;
	//Screen Glare//
	#ifdef screenSunGlare
    vec3 screensunGlare = pow(sunDist*0.04, 2.2) * sunCol;
		 screensunGlare = 1.0 - exp( -screensunGlare );
		 screensunGlare *= (1-wxRain);
	#endif
	//Atmosphere Glare//
    vec3 atmoGlare = pow(sunDist*2.2, 0.1) * sunCol;
		 atmoGlare = 1.0 - exp( -atmoGlare );
		 atmoGlare *= (1-wxRain);

	//Reflected sun//
		float moonOnWater = float(dot(shadowLightPosition, sunPosition) < 0.0) * iswater;
		vec3 lightDir = shadowLightPosition * 0.01;
		vec3 viewDir = normalize(-viewPos.xyz);
		vec3 halfVec = normalize(lightDir + viewDir);
		
		float NdotH = max(dot(waterNormal, halfVec), 0.0);
		
		float sparkle = pow(NdotH, mix(256.0, 1024.0, moonOnWater)) * mix(3.0, 12.0, moonOnWater);
		if (iswater > 0.5) {
			// Same energy as the pow 256 lobe, a smaller sun is just brighter.
			// The wave detail lost to distance widens it into a glitter path
			float aRef    = mix(float(waterSunWidth), min(float(waterSunWidth), 0.044), moonOnWater);
			float aEnergy = mix(0.088, 0.044, moonOnWater);
			waveViewDist = length(viewPos.xyz);
			float a2   = aRef * aRef + min(waveLostSlopeVar(), 0.2);
			float d    = NdotH * NdotH * (a2 - 1.0) + 1.0;
			// GGX has a long faint tail, looking down at the water that tail turned the sun into a big
			// blotchy blob. Beckmann drops off fast so looking down uses that, looking across keeps
			// GGX since the tail is what stretches the sun into a path at sunset
			float c2     = max(NdotH * NdotH, 1e-4);
			float lobeG  = (a2 * a2) / max(d * d, 1e-8);
			float lobeB  = exp(-(1.0 - c2) / (c2 * a2)) / (c2 * c2);
			vec3  upV    = vec3(gbufferModelViewInverse[0].y, gbufferModelViewInverse[1].y, gbufferModelViewInverse[2].y);
			float lookDown = smoothstep(0.2, 0.5, dot(viewDir, upV));   // 0 looking across, 1 looking down
			sparkle    = mix(3.0, 12.0, moonOnWater) * (aEnergy * aEnergy / a2) * mix(lobeG, lobeB, lookDown);
		}
		//sparkle *= lightMap.t; // Covered by water shadow, not needed
		sparkle *= (1.0 - wxRain) * 1.5 * transitionFade * ShadowVisibility;   // Reduce in rain
		vec3 reflectSun = sunCol * sparkle;


	float sunStr = sunStrength;
	if (ToneMap == 0) {
		sunStr *= 0.4;
	}

	vec4 tpos = gbufferProjection * vec4(shadowLightPosition, 1.0);
		 tpos.xyz /= tpos.w;
	vec2 lightPos = tpos.xy / tpos.z * 0.5;


	//Final sky and sun colour//
	sunStr *= 0.05;
	float sunAboveHorizon = smoothstep(-0.02, 0.04, sunElevation);
	float discGate = max(sunAboveHorizon, atmMoon);
	#ifdef screenSunGlare
	float visibleSun = float(texture2D(depthtex1, rsScreenTap(lightPos + 0.5)).r >= 1.0);   // sun position is screen uv
	vec3 finalGlare = (screensunGlare) * sunStr * (1.0 - ((time2[1].y)*wxRain)) * transitionFade * float(isEyeInWater == 0) * visibleSun * transitionFade * discGate;
	#else
	vec3 finalGlare = vec3(0.0);
	#endif

	vec3 finalSun = (mainSun + sunGlare + atmoGlare*atmoStr*transitionFade) * (1.0 - ((time2[1].y)*wxRain) * 0.7) * float(isEyeInWater == 0) * sunStr * transitionFade * discGate;

	
	////Colours////
	vec4 color = texture2D(colortex0, texcoord.st)+vec4(finalGlare * float(!isSky(texcoord, Depth)), 0.0);
	vec3 skyBase = texture2D(colortex9, texcoord.st).rgb;
	#if !defined NETHER && !defined END
	// sky below the horizon, vanilla's sky plane doesn't reach it when high up
	// only near and below the horizon, gbuffers_skybasic draws the rest
	if (isSky(texcoord, Depth)) {
		vec3 rdSky = normalize(mat3(gbufferModelViewInverse) * viewPos.xyz);
		if (rdSky.y < 0.08) {
			vec3 moonSky = normalize(mat3(gbufferModelViewInverse) * moonPosition);
			atmSkyWx = wxSkyDir(rdSky, cameraPosition);
			skyBase = atmSky(colortex15, vec2(viewWidth, viewHeight), rdSky, atmSunTrue);
			atmSkyWx = -1.0;
			skyBase = max(atmSkyFinish(skyBase, rdSky, atmSunTrue, moonSky), vec3(0.0));
		}
	}
	#endif
	vec3 skyBoxCol = skyBase+finalSun+finalGlare;

	////Reflections////
	vec3 fragpos2 = vec3(0.0);
	if (iswater == 1.0){
	    fragpos2 = reconstructViewPosOpaque(texcoord, Depth1);
	}

    float glare = pow(sunDist*0.07, 2.0);
		  glare = 1.0 - exp( -glare );
		  glare *= 150.0 * (1.0 - wxRain) * (1.0 - time2[1].y);
		  glare = clamp(glare, 0.0, 2.0);

	float sunAngleCosine = 1.0 - clamp(dot(normalize(viewPos.rgb), shadowLightPosition * 0.01), 0.0, 1.0);
		  sunAngleCosine = pow(sunAngleCosine, 2.0)*(3.0 - 2.0 * sunAngleCosine);
		  sunAngleCosine = 1.0 / sunAngleCosine - 1.0;
		  sunAngleCosine = 1.0 - exp( -sunAngleCosine);


	///Caustics///
    #ifdef Caustics
	float WaterShadowVisibility = 1.0;
    if (iswater == 1.0 || isEyeInWater == 1) {
        WaterShadowVisibility = shadowSample(worldPos1).r 
                              * transitionFade * Diffuse;
        if (WaterShadowVisibility > 0.01) {
            vec3  causticSun = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
            float causticD   = causticWaterDepth(worldPos1, causticSun,
                                                 (iswater == 1.0 && isEyeInWater == 0) ? worldPos.y - worldPos1.y : -1.0);
            float caustic    = waterCausticsFloor(worldPos1, causticD, causticSun);
            color.rgb *= mix(1.0, caustic, WaterShadowVisibility);
        }
    }
    #endif

	///Lightmap///
	lightMap.t = clamp(lightMap.t, ((1-nightVision)*min_skyLightMap)+(0.5*nightVision), 1.0);
	lightMap.t = pow(lightMap.t*(1-darknessLightFactor), 0.65);


	////GlassLighting////
	if (isglass == 1.0 || isslime == 1.0) {
		color.rgb *= clamp(1 + ShadowVisibility, 1.0, 1.2);

		#define translucentSssStrength 0.9
		float translucentSSS = texture2D(colortex3, texcoord).r;
		vec3  lDir        = shadowLightPosition * 0.01;
		vec3  vDir        = normalize(-viewPos.xyz);
		float phase       = mix(0.3, 1.0, clamp(-dot(vDir, lDir) * 0.5 + 0.5, 0.0, 1.0)); // forward scatter
		float backface    = clamp(1.0 - dot(viewNormal, lDir) * 2.0, 0.0, 1.0);           // light on the far side
		float transmission = ShadowVisibility * phase * backface * lightMap.t * transitionFade * translucentSSS;
		color.rgb += color.rgb * sunCol * transmission * translucentSssStrength;
	}

	////Fog////
	if (iswater == 1.0 && isEyeInWater < 0.5){
		color.rgb = getWaterDepthFog(color.rgb, viewPos.xyz, fragpos2, iswater, lightMap.t, rawSkyLightMap);
	}

	#ifdef volumetricLight
	// underwater sun shafts, above water the fog is applied in composite3
	if (isEyeInWater == 1 && !isSky(texcoord, Depth)) {
		color.rgb = applyVolFogWater(color.rgb, sunCol);
	}
	#endif

	if (isEyeInWater == 1.0){
		color.rgb = getUnderwaterFog(color.rgb, viewPos.xyz, lightMap.t);
	}

/* DRAWBUFFERS:06935 */
	gl_FragData[0] = vec4(color); //colortex0
	gl_FragData[1] = vec4(reflectSun, 0.0); //colortex6
	gl_FragData[2] = vec4(skyBoxCol, 1.0); //colortex9
	gl_FragData[3] = vec4(ShadowVisibility, 0.0, 0.0, 0.0);   // r = sun visibility on water, for composite3
	gl_FragData[4] = waveOut;   // colortex5, water normal for composite3
}
