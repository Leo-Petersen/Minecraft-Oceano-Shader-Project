#include "/lib/wxRain.glsl"

uniform sampler2D lightmap;
uniform sampler2D texture;
uniform sampler2D colortex2;
uniform sampler2D normals;
uniform sampler2D noisetex;
uniform sampler2D specular;

uniform float frameTimeCounter;
uniform float rainStrength;
uniform float nightVision;
uniform float viewWidth;
uniform float viewHeight;
uniform float darknessLightFactor;
uniform float far;

uniform int isEyeInWater;
uniform int frameCounter;
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;

uniform ivec2 atlasSize;

uniform vec3 shadowLightPosition;
uniform vec3 sunPosition;

uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;

varying float material;
varying float dist;

varying vec2 lmcoord;
varying vec2 texcoord;
varying vec2 tileMin;
varying vec2 tileMax;
varying vec2 vtexcoord;
varying vec4 vtexcoordam;
varying float tangentW;

varying vec3 viewNormal;
varying vec3 viewVector;
varying vec3 wpos;

varying vec4 glcolor;

varying mat3 tbnMatrix;

vec3 atmSunTrue = normalize(mat3(gbufferModelViewInverse) * sunPosition);

#include "/lib/settings.glsl"
#include "/lib/waterBump.glsl"
#include "/lib/time.glsl"
#include "/lib/lightCol.glsl"
#include "/lib/encode.glsl"
#include "/lib/sharedLighting.glsl"

vec3 parallaxViewVec = vec3(viewVector.x, viewVector.y * tangentW, viewVector.z);
#define pomViewVector parallaxViewVec
#include "/lib/parallax.glsl"


vec3 toNDC(vec3 pos){
	vec4 iProjDiag = vec4(gbufferProjectionInverse[0].x, gbufferProjectionInverse[1].y, gbufferProjectionInverse[2].zw);
    vec3 p3 = pos * 2. - 1.;
    vec4 fragpos = iProjDiag * p3.xyzz + gbufferProjectionInverse[3];
    return fragpos.xyz / fragpos.w;
}

float Bayer2(vec2 a) { a = floor(a); return fract(dot(a, vec2(0.5, a.y * 0.75))); }
float Bayer4(vec2 a)  { return Bayer2(0.5 * a) * 0.25 + Bayer2(a); }
float Bayer8(vec2 a)  { return Bayer4(0.5 * a) * 0.25 + Bayer2(a); }

void main() {
	RS_FRAG_CULL
	
	#ifdef DISTANT_HORIZONS
    float dither = Bayer8(gl_FragCoord.xy);
    float minDist = (dither - 0.75) * 16.0 + far;
    if (dist >= minDist) discard;
	#endif

	float iswater = float(material > 0.08 && material < 0.10);
    float isglass = float(material > 0.10 && material < 0.12);
	float ishoney = float(material > 0.12 && material < 0.14);
	float isice = float(material > 0.14 && material < 0.16);
	float isportal = float(material > 0.16 && material < 0.18);

	mat3 pTBN = tbnMatrix;
	pTBN[0].y *= tangentW; pTBN[1].y *= tangentW; pTBN[2].y *= tangentW;
	vec2 surfUV = texcoord;
	float pomShadow = 1.0;
	float pomAO = 1.0;
	#if defined Parallax && defined ParallaxTranslucents
	if (iswater < 0.5 && isportal < 0.5 && material < 0.185) {
		surfUV = calcParallax();
		pomAO = parallaxAO();
		#ifdef ParallaxShadow
		pomShadow = parallaxShadow(pTBN * normalize(shadowLightPosition));
		#endif
	}
	#endif

	float pbrSmoothness = textureGrad(specular, surfUV, dFdxyTex[0], dFdxyTex[1]).r;
	
	vec3 fragpos = toNDC(vec3(rsFragScreenUV, gl_FragCoord.z));
	
	float rawSkyLight = lmcoord.t;
	float rawTorchLight = lmcoord.s;
	
	float processedSkyLight = processSkyLight(rawSkyLight, nightVision, darknessLightFactor);
	
	float heldLightValue = max(float(heldBlockLightValue), float(heldBlockLightValue2));
	float handlight = clamp((heldLightValue - 1.5 * length(fragpos)) / 18.0, 0.0, 0.9333);
	
	float processedTorchLight = processTorchLight(rawTorchLight, rawSkyLight, processedSkyLight, 
	                                               handlight, darknessLightFactor);

	vec4 color = (iswater > 0.5) ? vec4(0.0) : textureGrad(texture, surfUV, dFdxyTex[0], dFdxyTex[1]) * glcolor;
	vec3 albedo = color.rgb;

	// Water Lighting //
	if (iswater > 0.5) {
		// The water surface adds no coloured light
		color.rgb = vec3(0.0);

		// The water surface absorbs nothing
		if (isEyeInWater < 1.0) {
			color.a = 0.0;
		} else {
			float skylightMap = texture2D(colortex2, texcoord).t;
			skylightMap = clamp(skylightMap, min_skyLightMap, 1.0);
			skylightMap = pow(skylightMap, 0.1);
			float transparencyFactor = 0.35 * getTransparencyFactor() * skylightMap;

			color = texture2D(texture, texcoord) * glcolor * texture2D(lightmap, lmcoord);
			color.rgb *= transparencyFactor;
			color.a   *= 0.5;
		}
	}
	// Transparent Lighting //
	else {
		float NdotL = max(dot(viewNormal, normalize(shadowLightPosition)), 0.0);
		float diffuse = NdotL * 0.7 + 0.3;
		
		float transparencyFactor = getTransparencyFactor();
		
		float undergroundBlend = smoothstep(0.0, 0.3, rawSkyLight);
		
		vec3 shadowCol = vec3(0.08, 0.12, 0.18);
		vec3 flatAmbient = pow(shadowCol, vec3(0.3)) * undergroundBlend * (1.0 - wxRain * 0.2);
		vec3 undergroundAmbient = vec3(0.025, 0.028, 0.035) * (1.0 - undergroundBlend) * 5.0;
		vec3 ambient = (flatAmbient * 0.25 + undergroundAmbient) * pomAO;
		
		float lightStrength = lightStr * 4.0 * transparencyFactor * lightSwapFade * lowSunDirect;
		vec3 sunLight = sunlightCol * diffuse * processedSkyLight * lightStrength * (1.0 - wxRain * 0.65) * pomShadow;
		
		vec3 torchLight = getTorchLighting(processedTorchLight, albedo);
		
		color.rgb = albedo * (ambient + sunLight * 0.2) + torchLight;
		
		#ifdef skyLightMap
		color.rgb *= processedSkyLight;
		#endif
		
		color.rgb *= transparencyFactor * 3.33;
	}

	// Nether Portal Effect //
	if (isportal > 0.5) {
		float t = frameTimeCounter;
		vec3 viewDir = normalize(viewVector);
		
		vec2 tileSize = tileMax - tileMin;
		
		float tunnelDepth = max(abs(dot(normalize(viewVector), vec3(0.0, 0.0, 1.0))), 0.3);
		
		vec3 voidColor = vec3(0.05, 0.005, 0.1);
		
		vec3 portalColor = vec3(0.0);
		float totalWeight = 0.0;
		
		for (int i = 0; i < 8; i++) {
			float depth = float(i) / 7.0;
			
			vec2 tilePx = tileSize * vec2(atlasSize);
			vec2 offset = viewDir.xy * depth * (tilePx.x / 128.0) * 0.1;
			
			float angle = depth * 0.4 + t * 0.15;
			float s = sin(angle);
			float c = cos(angle);
			offset = vec2(offset.x * c - offset.y * s, offset.x * s + offset.y * c);
			
			vec2 layerUV = tileMin + mod(texcoord - tileMin + offset, tileSize);
			vec3 layerColor = texture2D(texture, layerUV).rgb * glcolor.rgb;
			
			layerColor = pow(layerColor, vec3(1.4));
			
			float fade = 1.0 - depth * 0.85;
			vec3 depthTint = mix(vec3(1.0), vec3(0.35, 0.12, 0.65), depth);
			layerColor = mix(voidColor, layerColor * depthTint * fade, tunnelDepth);
			
			float layerPulse = sin(t * (1.5 + depth * 2.0) + depth * 3.14) * 0.12 + 0.88;
			layerColor *= layerPulse;
			
			float weight = pow(1.0 - depth * 0.6, 1.5);
			portalColor += layerColor * weight;
			totalWeight += weight;
		}
		
		portalColor /= totalWeight;
		
		float luma = dot(portalColor, vec3(0.3, 0.1, 0.6));
		portalColor = mix(portalColor * 0.5, portalColor * 1.42, smoothstep(0.1, 0.4, luma));
		
		float pulse = sin(t * 2.0) * 0.1 + 0.9;
		portalColor *= pulse * 0.85;
		
		float brightness = dot(portalColor, vec3(0.3, 0.1, 0.6));
		portalColor += vec3(0.2, 0.06, 0.35) * smoothstep(0.25, 0.55, brightness) * pulse * 0.4;
		
		color.rgb = portalColor;
		color.a = 0.9;
	}

	// Normal map for glass //
	vec3 glassNormal = viewNormal;
	if (isglass > 0.5 || isice > 0.5 || ishoney > 0.5) {
		vec4 normalRaw = textureGrad(normals, surfUV, dFdxyTex[0], dFdxyTex[1]);
		vec2 normalXY = normalRaw.rg * 2.0 - 1.0;
		vec3 normalData = vec3(normalXY, sqrt(max(1.0 - dot(normalXY, normalXY), 0.0)));
		glassNormal = normalize(normalData * tbnMatrix);
		#if defined Parallax && defined ParallaxTranslucents && defined ParallaxSlopeNormals
		if (parallaxActive) {
			vec3 slopeView = normalize(vec3(-parallaxGradientSmooth, 1.0)) * pTBN;
			glassNormal = normalize(mix(glassNormal, slopeView, smoothstep(0.3, 1.2, length(parallaxGradient))));
		}
		#endif
	}

	// Water Surface //
	vec3  waterViewN = viewNormal;
	float waveHeight01 = 0.5;   // 0 trough, 0.5 calm, 1 crest
	float waveGlow     = 0.5;   // crest glow facing for composite3, 0.5 = flat

	if (iswater > 0.5) {
		waveViewDist = dist;
		vec3 faceWorldN = mat3(gbufferModelViewInverse) * viewNormal;
		vec3 worldDir   = normalize(mat3(gbufferModelViewInverse) * fragpos);

		if (abs(faceWorldN.y) > 0.5) {
			// top, or seen from below
			vec2 sampleXZ = wpos.xz;

			#ifdef ParallaxWater
			// Parallax occlusion, the water quad is the top of the waves and the ray is marched down
			// until it goes under the surface, so near crests hide the troughs behind them
			float pomFade = 1.0 - smoothstep(64.0, 112.0, dist);
			if (faceWorldN.y > 0.0 && worldDir.y < -0.001 && pomFade > 0.001) {
				float k     = float(WaterDepth) * pomFade;
				float hMax  = 2.5 * wavePomSigma * k;
				float range = 2.0 * hMax;
				float dy    = min(worldDir.y, -0.12);             // limits travel at grazing angles
				vec2  dirH  = worldDir.xz / -dy;                  // sideways travel per block of depth
				// about one step per 30 cm travelled, coarser steps skip crests
				float travel = range * length(dirH);
				int   steps = int(clamp(travel / 0.3, 6.0, float(WaterPoints)));
				// start offset changes every pixel and frame, TAA blends the stepping away
				float jitter = fract(52.9829189 * fract(dot(gl_FragCoord.xy + 5.588238 * float(frameCounter % 64), vec2(0.06711056, 0.00583715))));

				float pomMedFade = waveFades(waveViewDist).y;
				float prevRay  = 0.0;
				float prevSurf = clamp(wavePomHeight(wpos.xz, pomMedFade) * k, -hMax, hMax) - hMax;
				vec2  prevXZ   = wpos.xz;
				vec2  hitXZ    = wpos.xz + dirH * range;
				for (int i = 1; i <= 64; i++) {
					if (i > steps) break;
					float fr   = (float(i) - 1.0 + jitter) / float(steps);
					float rayY = -range * fr;
					vec2  cXZ  = wpos.xz + dirH * (range * fr);
					float surfY = clamp(wavePomHeight(cXZ, pomMedFade) * k, -hMax, hMax) - hMax;
					if (rayY <= surfY) {
						// secant between the last two samples
						float a = prevRay - prevSurf;
						float b = rayY - surfY;
						hitXZ = mix(prevXZ, cXZ, clamp(a / max(a - b, 1e-6), 0.0, 1.0));
						break;
					}
					prevRay = rayY; prevSurf = surfY; prevXZ = cXZ;
				}
				sampleXZ = hitXZ;
			}
			#endif

			vec4 surf  = waveSurface(sampleXZ);
			vec2 slope = surf.xy;

			#ifdef RainRipples
			if (rainStrength > 0.01 && dist < 70.0) {
				float ripFade = 1.0 - smoothstep(24.0, 70.0, dist);
				slope += rainRippleSlope(sampleXZ, frameTimeCounter, rainStrength * ripFade);
			}
			#endif

			vec3 waveN = waveNormalFromSlope(slope * waveSteepAt(dist));
			if (faceWorldN.y < 0.0) waveN = -waveN;
			waterViewN = normalize(mat3(gbufferModelView) * waveN);

			// for the depth shading and crest glow in composite3
			if (faceWorldN.y > 0.0) {
				waveHeight01 = clamp(surf.z / (8.0 * waveSigma) + 0.5, 0.0, 1.0);
				// crest glow facing, same spot as the normal so it follows the parallax
				#ifdef waveSmoothing
				waveGlow = waveGlowLean(surf, worldDir);
				#else
				waveGlow = waveGlowLeanCheap(sampleXZ, worldDir);
				#endif
			}
		} else {
			// sides of falling and flowing water
			vec2 slope = waveSurface(wpos.xz - wpos.y).xy;
			vec3 bump  = normalize(vec3(slope * 0.6, 1.0));
			waterViewN = normalize(bump * tbnMatrix);
		}
	}

	vec4 normalTangentSpace;
	if (isglass > 0.5 || isice > 0.5 || ishoney > 0.5) {
		normalTangentSpace = vec4(glassNormal * 0.5 + 0.5, 1.0);
	} else if (iswater > 0.5) {
		normalTangentSpace = vec4(waterViewN * 0.5 + 0.5, wavePackHeightGlow(waveHeight01, waveGlow));
	} else {
		normalTangentSpace = vec4(viewNormal * 0.5 + 0.5, 1.0);
	}


	if (isice > 0.5) {
		color.a = 0.96; // temp fix to stop ice looking weird
	}

	float sssBlue = textureGrad(specular, surfUV, dFdxyTex[0], dFdxyTex[1]).b * 255.0;
	float labSSS  = sssBlue >= 65.0 ? (sssBlue - 65.0) / 190.0 : 0.0;
	if (labSSS < 0.01) {
		if      (isglass > 0.5) labSSS = 0.5;
		else if (ishoney > 0.5) labSSS = 0.8;
		else if (isice   > 0.5) labSSS = 0.6;
	}

	if (iswater < 0.5 && color.a <= 0.01) discard;

/* DRAWBUFFERS:01253 */
	gl_FragData[0] = color;
	gl_FragData[1] = vec4(encodeNormal((isglass > 0.5 || isice > 0.5 || ishoney > 0.5) ? glassNormal : viewNormal), pbrSmoothness, 1);
	gl_FragData[2] = vec4(lmcoord, material, 1.0f);
	gl_FragData[3] = normalTangentSpace;
	gl_FragData[4] = vec4(labSSS, 0.0, 0.0, 0.5);   // alpha is labSSS's blend weight
}
