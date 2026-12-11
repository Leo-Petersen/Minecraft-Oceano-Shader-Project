#extension GL_ARB_shader_texture_lod : enable

varying vec2 texcoord;

uniform float viewWidth;
uniform float viewHeight;
uniform float far;
uniform float blindness;
uniform float darknessFactor;
uniform float rainStrength;
uniform float wetness;
uniform ivec2 eyeBrightnessSmooth;
uniform int isEyeInWater;

uniform vec3 sunPosition;

uniform sampler2D colortex0;
uniform sampler2D colortex2;
uniform sampler2D colortex9;
uniform sampler2D colortex13;   // .a = rain coverage
uniform sampler2D colortex10;
uniform sampler2D colortex15;  // sky-view LUT
uniform sampler2D depthtex0;
uniform sampler2D noisetex;

uniform float frameTimeCounter;
uniform float PI;
uniform int frameCounter;
uniform vec3 cameraPosition;
uniform vec3 shadowLightPosition;

uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;

/*
const int colortex12Format = RGBA16F;
const bool colortex12Clear = false;
const int colortex11Format = RGBA16F;
const bool colortex11Clear = false;
const int colortex10Format = RGBA16F;
const bool colortex10Clear = false;
*/

#include "/lib/settings.glsl"
#include "/lib/time.glsl"
#include "/lib/atmosphereLUT.glsl"
vec3 atmSunDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
vec3 atmSunTrue = normalize(mat3(gbufferModelViewInverse) * sunPosition);
varying vec3 atmSunFrame;
vec3 atmSun = atmSunFrame;
varying vec3 atmAmbFrame;
varying vec3 atmCloudAmbFrame;
vec3 atmAmb = atmAmbFrame;
#define atmosphereSun
#include "/lib/lightCol.glsl"
#include "/lib/clouds.glsl"
#include "/lib/dimensionSky.glsl"
#include "/lib/dh.glsl"
#include "/lib/lightningFlash.glsl"

float undergroundFix = clamp(mix(max(texture2D(colortex2, texcoord).t-2.0/16.0,0.0)*1.14285714286,1.0,clamp((eyeBrightnessSmooth.y/255.0-2.0/16.)*4.0,0.0,1.0)), 0.0, 1.0);

#include "/lib/nightSky.glsl"

void main(){
	vec3 color = texture2DLod(colortex0,texcoord.xy,0).rgb;
	float Depth = texture2D(depthtex0, texcoord).r;

	bool fromDH;
	vec4 viewPos = vec4(reconstructViewPos(texcoord, Depth, fromDH), 1.0);
	vec3 worldPos = mat3(gbufferModelViewInverse) * viewPos.xyz + gbufferModelViewInverse[3].xyz;

	#if defined NETHER || defined END
		// Flat gradient sky instead of the atmosphere LUT
		vec3 skyBoxCol = dimensionSky(normalize(worldPos), atmSunTrue);
	#else
		vec3 skyBoxCol = texture2D(colortex9, texcoord).rgb;
	#endif

	float blindnessFog = clamp(pow(length(worldPos.xz) / 1*blindness, 0.3) * 0.5, 0.0, 1.0);
	if (blindness > 0.0) color.rgb = mix(color*(1-blindness*0.5), color*0.04, blindnessFog);

	float darknessFog = clamp(pow(length(worldPos.xz) / 8*darknessFactor, 1.0) * 0.5, 0.0, 1.0);
	if (darknessFactor > 0.0) color = mix(color, color*0.04, darknessFog);

	vec3 sunDir = normalize(worldPos);

	float effects = blindness+darknessFactor;
	// float borderFog = clamp(pow(length(worldPos.xz) / far, 14.0)*0.7, 0.0, 1.0);
	if (!isSky(texcoord, Depth)) {
		// #ifdef BorderFog
		// if (iswater < 1.0) {
		// 	if (isEyeInWater < 0.9) color.rgb = mix(color.rgb, skyBoxCol*(1-effects*0.95), borderFog);
		// }
		// #endif
	} else {
		#if defined NETHER
			// Nether sky pixels keep the fog colour
		#elif defined END
		if (isEyeInWater < 0.9) {
			vec3 endSky = skyBoxCol;
			endSky += Nebula(sunDir);
			endSky += Stars(sunDir);
			color.rgb = endSky * (1.0 - effects * 0.95);
		}
		#else
		if (isEyeInWater < 0.9) {
			vec3 overworldSky = skyBoxCol;

			overworldSky += overworldNightSky(sunDir);
			overworldSky += lightningSky(sunDir);
			float rainCov = texture2D(colortex13, texcoord).a;
			color.rgb = (overworldSky * (1.0 - rainCov) + color.rgb) * (1.0 - effects * 0.95);
		}
		#endif
	}

	vec4  cloudLowRes = vec4(0.0, 0.0, 0.0, 1.0);
	float cloudDist   = 1e6;
	float cloudMarched = 0.0;   // 1.0 means this low-res texel actually ran a march this frame
	#ifdef VolumetricClouds
	{
		const int area = cloudUpscale * cloudUpscale;
		vec2 cornerSize = floor(vec2(viewWidth, viewHeight) / float(cloudUpscale));
		if (gl_FragCoord.x < cornerSize.x && gl_FragCoord.y < cornerSize.y) {
			ivec2 texel = ivec2(gl_FragCoord.xy);
			ivec2 checkerPos = cloudUpscale * texel + vcCheckerOffset(frameCounter % area);
			vec2  fullUV = (vec2(checkerPos) + 0.5) / vec2(viewWidth, viewHeight);

			#if defined NETHER || defined END
			{
				float sampleDepth = texture2D(depthtex0, fullUV).r;
				vec4 dClip = vec4(fullUV, 1.0, 1.0) * 2.0 - 1.0;
				vec4 dView = gbufferProjectionInverse * dClip; dView /= dView.w;
				vec3 worldDir = normalize(mat3(gbufferModelViewInverse) * dView.xyz);

				// Stop the march at the terrain
				float terrainDist = 1e9;
				if (!isSky(fullUV, sampleDepth)) {
					bool tFromDH;
					terrainDist = length(reconstructViewPos(fullUV, sampleDepth, tFromDH));
				}

				float dith = vcBayer8(vec2(checkerPos));
				dith = fract(dith + float(frameCounter / area) * 0.61803399);

				cloudLowRes = computeVolumetricClouds(worldDir, terrainDist, dith, cloudSteps, atmSunTrue.y, cloudDist);
				cloudMarched = 1.0;
			}
			#else
			// only march samples that will actually be composited!! DH terrain counts too
			if (isSky(fullUV, texture2D(depthtex0, fullUV).r)) {
				vec4 dClip = vec4(fullUV, 1.0, 1.0) * 2.0 - 1.0;
				vec4 dView = gbufferProjectionInverse * dClip; dView /= dView.w;
				vec3 worldDir = normalize(mat3(gbufferModelViewInverse) * dView.xyz);

				float dith = vcBayer8(vec2(checkerPos));
				dith = fract(dith + float(frameCounter / area) * 0.61803399);

				cloudLowRes = computeVolumetricClouds(worldDir, 1e9, dith, cloudSteps, atmSunTrue.y, cloudDist);
				cloudMarched = 1.0;
			}
			#endif
		}
	}
	#endif

	// Cloud Reflection Dome //
	// one ray per texel, the dither differs between neighbours so the bilinear read averages them
	#if defined VolumetricClouds && defined cloudReflections && !defined NETHER && !defined END && cloudUpscale > 1
	{
		ivec2 dp = ivec2(gl_FragCoord.xy) - vcDomeOrigin();
		if (all(greaterThanEqual(dp, ivec2(0))) && all(lessThan(dp, ivec2(vcDomeRes)))) {
			vec3  dir = vcDomeDir(dp);
			float dth = vcBayer8(vec2(dp));
			float ignoredDist;
			vcCheapLight = true;
			cloudLowRes = computeVolumetricClouds(dir, cloudReflDist, dth, cloudReflSteps, atmSunTrue.y, ignoredDist);
			vcCheapLight = false;
		}
	}
	#endif

/* RENDERTARGETS: 0,12,10 */
	gl_FragData[0] = vec4(color, 1.0);
	gl_FragData[1] = cloudLowRes;
	gl_FragData[2] = vec4(texelFetch(colortex10, ivec2(gl_FragCoord.xy), 0).rg, cloudDist, cloudMarched);

}
