#include "/lib/wxRain.glsl"

#include "/lib/voxel_settings.glsl"
#include "/lib/settings.glsl"
#include "/lib/encode.glsl"
#include "/lib/jitterSeq.glsl"

// for Material Reflections
// colortex4: .rgb = reflection environment, .a = packed albedo
#ifdef materialReflections
/*
const int colortex4Format = RGBA32F;
*/
#endif

uniform sampler2D colortex0; // .rgb = color
uniform sampler2D colortex1; // .stp = VIEWNormal
uniform sampler2D colortex2; // .s = torchLightMap, .t = skyLightMap, .p = material
uniform sampler2D colortex9;
uniform sampler2D colortex13;
uniform sampler2D colortex15;  // sky-view LUT

uniform sampler2D shadowcolor0;
uniform sampler2D shadowcolor1;
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;

uniform sampler2DShadow shadowtex0;
uniform sampler2DShadow shadowtex1;

uniform sampler2D noisetex;
uniform sampler2D specular;

uniform sampler3D floodfillSampler;
uniform sampler3D floodfillSamplerCopy;


uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelView, gbufferModelViewInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform mat4 shadowProjectionInverse;

uniform int frameCounter;
#if defined shadowMap && defined BounceLight && defined BounceRSM && defined bounceTemporal && !defined NETHER && !defined END
uniform sampler2D bncHistSampler;   // smoothed bounce terms, bounceTerms.glsl
uniform mat4 gbufferPreviousModelView;
uniform mat4 gbufferPreviousProjection;
uniform vec3 previousCameraPosition;
#endif
uniform int isEyeInWater;
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;
uniform int heldItemId;
uniform int heldItemId2;

uniform float frameTimeCounter;
uniform float rainStrength;
uniform float far;
uniform float nightVision;
uniform float darknessFactor;
uniform float darknessLightFactor;
uniform float viewHeight, viewWidth;
uniform float aspectRatio;
uniform float wetness;
#if !defined NETHER && !defined END
#ifndef AM_SAMPLER_DECLARED
#define AM_SAMPLER_DECLARED
uniform sampler2D amSampler;   // texel 6 r = can it rain in this biome
#endif
#define biomeWetness (wetness * texelFetch(amSampler, ivec2(6, 0), 0).r)
#else
#define biomeWetness wetness
#endif
uniform float PI;

uniform vec3 shadowLightPosition;
uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;

uniform ivec2 eyeBrightnessSmooth;

varying vec2 texcoord;


#define atmosphereSun

vec3 atmSunDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
vec3 atmSunTrue = normalize(mat3(gbufferModelViewInverse) * sunPosition);

#include "/lib/time.glsl"
#include "/lib/atmosphereLUT.glsl"
varying vec3 atmSunFrame;
vec3 atmSun = atmSunFrame;
varying vec3 atmAmbFrame;
vec3 atmAmb = atmAmbFrame;
#include "/lib/lightCol.glsl"
#include "/lib/lighting.glsl"
#include "/lib/brdf.glsl"
#include "/lib/vx/blocklightColor.glsl"
#include "/lib/waterBump.glsl"
#define WATER_REFLECTED_CAUSTICS
#include "/lib/caustics.glsl"
#include "/lib/dh.glsl"
#include "/lib/lightningFlash.glsl"
#include "/lib/cloudShadow.glsl"
#include "/lib/gtao.glsl"
#if defined skyAmbient && !defined NETHER && !defined END
#include "/lib/skyAmbient.glsl"
#endif

const vec3 voxelVolumeSize = vec3(voxelVolumeRes, voxelVolumeRes * 0.5, voxelVolumeRes);

vec3 worldToVoxelUV(vec3 worldPos) {
    vec3 voxelPos = worldPos + fract(cameraPosition) + voxelVolumeSize * 0.5;
    return voxelPos / voxelVolumeSize;
}

float undergroundFix; // set in main()

float transparencyFactor =  0.5 * (time[0]) +
                            0.9 * (time[1]) +
                            0.9 * (time[2]) +
                            0.9 * (time[3]) +
                            0.5 * (time[4]) +
                            0.3 * (time[5]);

float shadowFactor =  0.75 * (time[0]) +
                      0.90 * (time[1]) +
                      0.90 * (time[2]) +
                      0.90 * (time[3]) +
                      0.75 * (time[4]) +
                      0.25 * (time[5]);

#if defined NETHER || defined END
    float torchFactor = 1.0;   // no daylight
#else
    float torchFactor = mix(1.0, 0.33, smoothstep(-0.05, 0.12, atmSunTrue.y));
#endif

float causticTimeFactor =  0.6 * (time[0]) +
                           1.0 * (time[1]) +
                           1.0 * (time[2]) +
                           1.0 * (time[3]) +
                           0.6 * (time[4]) +
                           0.7 * (time[5]);

#if defined shadowMap && defined BounceLight && defined BounceRSM && defined bounceTemporal && !defined NETHER && !defined END
#include "/lib/bounceTerms.glsl"
#endif

void main() {
    // Early out for sky pixels
    if (isSky(texcoord, Depth)) {
        vec3 color = texture2D(colortex0, texcoord).rgb;
        #if !defined NETHER && !defined END
        if (isEyeInWater == 0) color = vec3(0.0);
        #endif
        #ifdef materialReflections
        /* DRAWBUFFERS:04 */
        gl_FragData[0] = vec4(color, 1.0);
        gl_FragData[1] = vec4(0.0);
        #else
        /* DRAWBUFFERS:0 */
        gl_FragData[0] = vec4(color, 1.0);
        #endif
        return;
    }

    vec3 color = texture2D(colortex0, texcoord).rgb;
    vec3 albedo = color;

    //// Materials ////
    vec4 colortex2Map = texture2D(colortex2, texcoord); // .s = torchLightMap, .t = skyLightMap, .p = material
    vec4 colortex1Map = texture2D(colortex1, texcoord); // .rg = ViewNormal, ba = specular/roughness
    float material = colortex2Map.p;
    undergroundFix = clamp(mix(max(colortex2Map.t - 2.0 / 16.0, 0.0) * 1.14285714286, 1.0, clamp((eyeBrightnessSmooth.y / 255.0 - 2.0 / 16.0) * 4.0, 0.0, 1.0)), 0.0, 1.0);
    float isglass = float(material > 0.10 && material < 0.12);
    // FORMAT: colortex2.a = parallax self shadow (high 4 bits) + sunk depth (low 4 bits, inverted)
    float parallaxPacked    = floor(colortex2Map.a * 255.0 + 0.5);
    float parallaxShadow    = floor(parallaxPacked / 16.0) / 15.0;
    float parallaxSunkDepth = (15.0 - mod(parallaxPacked, 16.0)) / 15.0 * parallaxDepth;
    float iswater = float(material > 0.08 && material < 0.10);
    bool isHand = material > 0.96 && material < 0.98;

    // Beacon beams and lightning
    if (material > 0.92 && material < 0.94) {
        color *= mix(torchFactor, 1.0, wxRain * 0.6);
        #ifdef materialReflections
        /* DRAWBUFFERS:04 */
        gl_FragData[0] = vec4(color, 1.0);
        gl_FragData[1] = vec4(0.0);
        #else
        /* DRAWBUFFERS:0 */
        gl_FragData[0] = vec4(color, 1.0);
        #endif
        return;
    }

    vec4 extraData = texture2D(colortex13, texcoord);
    float emission = extraData.r;
    float textureAO = extraData.b;
    float sssAmount = extraData.a;

    //// Setup LightMap ////
    vec2 lightMap = colortex2Map.st;
    float rawSkyLight = lightMap.t;
         lightMap.t = clamp(lightMap.t, ((1.0 - nightVision) * min_skyLightMap) + (0.5 * nightVision), 1.0);
         lightMap.t = pow(lightMap.t * (1.0 - darknessLightFactor), 0.5);

    vec3 normal = normalize(decodeNormal(colortex1Map.xy));
    viewNormal = normal;

    bool fromDH;
    vec4 viewPos = vec4(reconstructViewPos(texcoord, Depth, fromDH), 1.0);
    vec3 worldPos = mat3(gbufferModelViewInverse) * viewPos.xyz + gbufferModelViewInverse[3].xyz;

    vec3 worldNormal = mat3(gbufferModelViewInverse) * normal;
    float NdotL = max(dot(normal, normalize(shadowLightPosition)), 0.0);

    // plants are thin panels, offset the shadow sample toward the sun on both sides
    bool  isPlant      = material > 0.025 && material < 0.04;
    float shadowNdotL  = isPlant ? abs(dot(normal, normalize(shadowLightPosition))) : NdotL;
    vec3  shadowNormal = (isPlant && dot(normal, shadowLightPosition) < 0.0) ? -worldNormal : worldNormal;
    // shadow.vsh pushes plants and leaves toward the sun (~0.15 blocks) so grass still shadows the ground
    bool  isFoliage    = isPlant || (material > 0.005 && material < 0.015);   // plants + leaves
    float foliagePush  = isFoliage ? 0.0001 : 0.0;

    vec3 pomShadowOffset = vec3(0.0);
    vec3 pomDpx = dFdx(worldPos), pomDpy = dFdy(worldPos);   // outside any branch
    #ifdef Parallax
    if (parallaxSunkDepth > 0.0) {
        vec3 gN = cross(pomDpx, pomDpy);                      // geometric face normal, snapped to the block axis
        vec3 aN = abs(gN);
        gN = (aN.x > aN.y && aN.x > aN.z) ? vec3(sign(gN.x), 0.0, 0.0) : ((aN.y > aN.z) ? vec3(0.0, sign(gN.y), 0.0) : vec3(0.0, 0.0, sign(gN.z)));
        vec3 Vw = mat3(gbufferModelViewInverse) * normalize(viewPos.xyz);
        if (dot(gN, Vw) > 0.0) gN = -gN;
        vec3 Lw = mat3(gbufferModelViewInverse) * normalize(shadowLightPosition);
        float NdV = max(-dot(gN, Vw), 0.02);
        float NdL = dot(gN, Lw);
        if (NdL > 0.05) pomShadowOffset = Vw * (parallaxSunkDepth / NdV) + Lw * (parallaxSunkDepth / NdL);
    }
    #endif
    vec3 shadowBasePos = worldPos + pomShadowOffset;
    #ifdef PixelLockedShadows
        vec3 snapSrcPos = worldPos;
        #ifdef TAA
        if (!fromDH) {
            // this frame's jitter in buffer uv, half a rendered pixel at any render scale
            vec2 uvJitter = 0.5 * taaJitterOffset(frameCounter) / vec2(viewWidth, viewHeight);

            bool dhUnused;
            vec3 viewUnjit = reconstructViewPos(texcoord - uvJitter, Depth, dhUnused);
            snapSrcPos = mat3(gbufferModelViewInverse) * viewUnjit + gbufferModelViewInverse[3].xyz;
        }
        #endif
        shadowBasePos = snapShadowPos(snapSrcPos + pomShadowOffset);
    #endif
    #if defined shadowPCSS && !defined PixelLockedShadows
        // normal offset in shadow texels, a texel is ~0.04 blocks at your feet but ~0.14 at 128 blocks out
        float shadowTexelBlocks = 2.0 / (float(shadowMapResolution) * shadowProjection[0][0] * distort(ShadowSpace(shadowBasePos).xy));
        vec3 shadowWorldPos = shadowBasePos + shadowNormal * shadowTexelBlocks * mix(0.5, 1.5, 1.0 - shadowNdotL);
    #else
        vec3 shadowWorldPos = shadowBasePos + shadowNormal * 0.04 * (1.0 - shadowNdotL);
    #endif

    float distNorm = 120.0;
    #ifdef DISTANT_HORIZONS
        distNorm = max(120.0, dhRenderDistance * 0.5);
    #endif
    #if defined fakeCloudShadows && !defined realCloudShadows
    float clouddistFactor = length(worldPos.xz) / far;
          clouddistFactor = pow(clouddistFactor, 2.2);
          clouddistFactor = 1.0 - exp(-0.24 * clouddistFactor);
    #endif
    float distFactor = length(worldPos.xz) / distNorm;
          distFactor = pow(distFactor, 2.2);
          distFactor = 1.0 - exp(-1.2 * distFactor);

    vec3 skyBoxCol = texture2D(colortex9, texcoord.st).rgb;

	vec2 specularMap = colortex1Map.ba;
    vec3 openAmbient = vec3(0.0);   // ambient an unoccluded surface gets
    vec3 diffuseLight = vec3(0.0);  // light arriving at the surface

    // LabPBR metals have no diffuse
    float isMetal = 0.0;
    #if defined materialReflections && defined hardcodedMetals
        // material > 0, entities, particles etc
        isMetal = float(specularMap.g * 255.0 > 229.5 && material > 0.0);
    #endif
    float diffuseWeight = mix(1.0, metalDiffuse, isMetal);
    float roughness = clamp(1.0 - specularMap.r, 0.01, 0.99);
    
    float Diffuse = calculateDiffuse(shadowLightPosition * 0.01, normalize(-viewPos.xyz), normal, roughness);

    //// Calculate LightMap Colour and Values ////
    float ao = 1.0;
    #ifdef AO
        // GTAO, not on DH terrain, it flashed there
        if (Depth >= 0.56 && !fromDH) ao = gtao(texcoord, viewPos.xyz, normal, false);
        ao = pow(ao, aoStrength);
    #endif
   
    float heldLightValue = max(float(heldBlockLightValue), float(heldBlockLightValue2));
    #if defined NETHER
        float handlight = clamp(((heldLightValue * 1.2) - 1.5 * length(viewPos.xyz)) / 18.0, 0.0, 0.9333);
    #else
        float handlight = clamp(((heldLightValue * 1.2) - 2.0 * length(viewPos.xyz)) / 18.0, 0.0, 0.9333);
    #endif

    // Colored hand light
    vec3 handLightColor = vec3(0.0);
    if (heldBlockLightValue > 0) {
        vec3 col = getBlocklightColor(heldItemId);
        if (length(col) > 0.001) handLightColor = col;
    }
    if (heldBlockLightValue2 > 0) {
        vec3 col2 = getBlocklightColor(heldItemId2);
        if (length(col2) > 0.001) handLightColor = max(handLightColor, col2);
    }

    lightMap.s *= (1.0 - darknessLightFactor * 0.5);

    float originalBlockLight = lightMap.s;
    float torchTimeBlend = mix(1.0, torchFactor, rawSkyLight);
    #if defined NETHER
        lightMap.s = max(pow(lightMap.s, 1.8), handlight);
        float torchIntensity = lightMap.s * lightMap.s * 5.2;
    #elif defined END
        float torchmapLight = max(lightMap.s, handlight) * lightMap.t * torchTimeBlend;
        float torchmapCovered = max(lightMap.s, handlight) * (1.0 - lightMap.t);
        lightMap.s = (torchmapLight * pow(ao, 0.3) * 0.5) + torchmapCovered;

        float torchIntensity = lightMap.s * lightMap.s * 2.2;
    #else
        float torchmapLight = max(lightMap.s, handlight) * lightMap.t * torchTimeBlend;
        float torchmapCovered = max(lightMap.s, handlight) * (1.0 - lightMap.t);
        lightMap.s = (torchmapLight * pow(ao, 0.3) * 0.5) + torchmapCovered;

        float torchIntensity = lightMap.s * lightMap.s * 3.2;
    #endif
    
    // Default torch color
    vec3 torchColorBase = vec3(torchR, torchG, torchB) / 255.0;
    vec3 torchColorWarm = torchColorBase * vec3(1.0, 0.85, 0.7);
    vec3 defaultTorchColor = mix(torchColorWarm, torchColorBase, lightMap.s);

    //// Voxel Lighting ////
    vec3 voxelColor = vec3(0.0);
    float voxelStrength = 0.0;
    float voxelBlend = 0.0;
    
    #ifdef VoxelLighting
        vec3 samplePos = worldPos + worldNormal * 0.5;
        vec3 voxelUV = worldToVoxelUV(samplePos);
        
        if (all(greaterThan(voxelUV, vec3(0.01))) && all(lessThan(voxelUV, vec3(0.99)))) {
            vec3 lightVolume;
            if ((frameCounter & 1) == 0) {
                lightVolume = texture3D(floodfillSamplerCopy, voxelUV).rgb;
            } else {
                lightVolume = texture3D(floodfillSampler, voxelUV).rgb;
            }
            
            // Convert from compressed to linear
            vec3 voxelLight = pow(lightVolume, vec3(1.0 / floodfillRadius));
            voxelStrength = length(voxelLight);
            
            // Normalize to get just the color
            if (voxelStrength > 0.001) {
                voxelColor = voxelLight / voxelStrength;
            }
            
            // Edge fade
            vec3 edgeDist = min(voxelUV, 1.0 - voxelUV);
            float edgeFade = smoothstep(0.0, 0.1, min(min(edgeDist.x, edgeDist.y), edgeDist.z));
            
            voxelBlend = clamp(voxelStrength * floodfillBrightness, 0.0, 1.0) * edgeFade;
        }
    #else
        defaultTorchColor *= 1.5;
    #endif
    
    // When hand light dominates, use its color; otherwise use voxel/default
    vec3 voxelFallback = torchColorBase;
    vec3 voxelOrDefault = mix(voxelFallback, voxelColor * 2.0, voxelBlend);
    vec3 handColor = (length(handLightColor) > 0.001) ? handLightColor : defaultTorchColor;

    float totalWeight = originalBlockLight + handlight + 0.001;
    vec3 finalBlockLightColor = (voxelOrDefault * originalBlockLight + handColor * handlight) / totalWeight;
    vec3 torchTotal = finalBlockLightColor * torchIntensity * color;

    //// Setup Shadow Filter ////
    vec4 shadowCoord = ShadowSpace(shadowWorldPos);
    float shadowDistort = distort(shadowCoord.xy);
    shadowCoord.xy *= shadowDistort;
    shadowCoord.z /= 6.0;

    // fade a bit before the hard edge, without DH too so a lower shadow distance doesn't end in a hard line
    float shadowEdge = shadowDistance - 8.0;
    float shadowCoverage = 1.0 - smoothstep(shadowEdge - 12.0, shadowEdge, length(worldPos.xz));

    vec3 SampleCoords = shadowCoord.xyz * 0.5 + 0.5;

    // Interleaved gradient noise
    float IGN = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));

    #ifdef TAA
        float temporalOffset = float(frameCounter % 8) / 8.0;
        IGN = fract(IGN + temporalOffset);
    #endif

    float angle = IGN * 6.28318530718; // full rotation

    #ifdef PixelLockedShadows
        angle = 0.0;
    #endif

    //// Shadow Sampling ////
    vec3 ShadowAccum = vec3(0.0);

    vec3 flux = vec3(0.4);

    #ifdef BounceLight
        flux = vec3(0.0);
    #endif

    #ifdef shadowMap
    #ifdef DISTANT_HORIZONS
    if (fromDH) {
        float dhSh = 0.0;
        if (Diffuse > 0.001) {
            dhSh = GetDHShadow(viewPos.xyz, normalize(shadowLightPosition), IGN);
            #if defined fakeCloudShadows && !defined realCloudShadows
            dhSh *= fakeCloudShadow(worldPos, clouddistFactor);
            #endif
        }
        ShadowAccum = mix(vec3(0.0), sunlightCol*Diffuse*lightSwapFade*lowSunDirect*4*mix(1.0, 0.85, distFactor), dhSh);
    } else
    #endif
    {

        float filterSize = 0.0025 * filterStr * (1.0 + rainT * 1.2);

        float sinAngle = sin(angle);
        float cosAngle = cos(angle);

        const float goldenAngle = 2.39996323;
        float goldenCos = cos(goldenAngle);
        float goldenSin = sin(goldenAngle);

        vec2 dir = vec2(cosAngle, sinAngle);

        float shadowBias = getShadowBias(SampleCoords) + foliagePush;
        float waterLightPath = -2.0;

        // faces pointing away from the sun get no direct light, so skip the shadow map (far grass gets its Diffuse forced up later, keep it)
        // past the shadow map edge the result gets thrown away anyway, skip it too
        bool shadowFiltered = (Diffuse > 0.001 || (material > 0.025 && material < 0.04)) && shadowCoverage > 0.0;

        #if defined shadowPCSS && !defined PixelLockedShadows
        //// Contact Hardening (PCSS) ////
        if (shadowFiltered) {
            float blocksPerDepth = 12.0 / abs(shadowProjection[2][2]);        // shadow depth to blocks
            float uvPerBlock     = 0.5 * shadowProjection[0][0] * shadowDistort;
            float texelUV        = 1.0 / float(shadowMapResolution);
            float lightSize      = 0.05 * filterStr * (1.0 + rainT * 1.2);   // penumbra width per block from the caster
            float maxRadiusUV    = 6.0 * texelUV;                            // cap it, wider gets noisy with few samples
            float tanL           = min(sqrt(max(1.0 - shadowNdotL * shadowNdotL, 0.0)) / max(shadowNdotL, 0.05), 2.0);

            // Blocker search, center + 3 taps. shadowcolor1.g has the depth of every caster
            float searchUV     = clamp(16.0 * lightSize * uvPerBlock, texelUV, maxRadiusUV);
            float searchBias   = (0.05 + searchUV / uvPerBlock * tanL) / blocksPerDepth + foliagePush;  // don't count the receiver's own surface
            float blockerSum   = 0.0;
            float blockerCount = 0.0;
            bool  sawWater     = false;
            vec2  sDir         = vec2(cosAngle, sinAngle);
            for (int i = 0; i < 4; i++) {
                vec2 caster = textureLod(shadowcolor1, SampleCoords.xy + (i == 0 ? vec2(0.0) : sDir * searchUV), 0.0).rg;
                if (caster.r > 0.5) sawWater = true;   // water is handled by the transmittance path
                else if (caster.g < SampleCoords.z - searchBias) { blockerSum += caster.g; blockerCount += 1.0; }
                if (i > 0) sDir = vec2(sDir.x * -0.5 - sDir.y * 0.8660254, sDir.x * 0.8660254 + sDir.y * -0.5);  // 120 degrees
            }

            if (blockerCount < 0.5 && !sawWater) {
                // nothing between this point and the sun, skip the filter
                shadowFiltered = false;
                ShadowAccum = sunlightCol * float(lightingQuality);
            } else {
                float blockerDist = blockerCount > 0.5 ? (SampleCoords.z - blockerSum / blockerCount) * blocksPerDepth : 0.0;
                filterSize = clamp(blockerDist * lightSize * uvPerBlock, texelUV, maxRadiusUV);
                // bias grows with the filter so wide penumbras don't self shadow
                shadowBias = (0.03 + (shadowTexelBlocks + filterSize / uvPerBlock) * tanL * 0.5) / blocksPerDepth + foliagePush;
            }
        }
        #endif

        if (shadowFiltered)
        for (int i = 0; i < lightingQuality; i++) {
            float radius = sqrt((float(i) + 0.5) / float(lightingQuality));
            vec2 offset = dir * radius;

            ShadowAccum += TransparentShadowHardware(vec3(SampleCoords.xy + offset * filterSize, SampleCoords.z), SampleCoords, transparencyFactor, shadowBias, waterLightPath);

            dir = vec2(
                dir.x * goldenCos - dir.y * goldenSin,
                dir.x * goldenSin + dir.y * goldenCos
            );
        }

        // Under water, sunlight arrives refracted steeper and weaker
        if (waterLightPath >= 0.0) {
            vec3  lightDirWorld = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
            vec3  refrDirWorld  = waterRefractedLightDir(lightDirWorld);
            float cosI = max(lightDirWorld.y, 0.0);
            float fresnelT = 1.0 - (0.02 + 0.98 * pow(1.0 - cosI, 5.0));
            float beam = fresnelT * cosI / refrDirWorld.y;
            vec3  refrDirView = mat3(gbufferModelView) * refrDirWorld;
            Diffuse = calculateDiffuse(refrDirView, normalize(-viewPos.xyz), normal, roughness) * beam;
        }

        ShadowAccum /= float(lightingQuality);
        ShadowAccum *= parallaxShadow;

        #ifdef DISTANT_HORIZONS
        if (shadowCoverage < 0.999) {
            float dhSh = 0.0;
            if (Diffuse > 0.001) {
                dhSh = GetDHShadow(viewPos.xyz, normalize(shadowLightPosition), IGN);
                #if defined fakeCloudShadows && !defined realCloudShadows
                dhSh *= fakeCloudShadow(worldPos, clouddistFactor);
                #endif
            }
            //vec3 dhShadowVal = mix(shadowDistColor, sunlightCol * Diffuse * lightSwapFade * 5.0, dhSh);
            vec3 dhShadowVal = mix(vec3(0.0), sunlightCol * Diffuse * lightSwapFade * lowSunDirect * 5.0, dhSh);
            // Blend from map shadow to DH trace
            ShadowAccum = mix(dhShadowVal, ShadowAccum, shadowCoverage);
        } else {
            ShadowAccum = mix(sunlightCol, ShadowAccum, shadowCoverage);
        }
        #else
        ShadowAccum = mix(sunlightCol, ShadowAccum, shadowCoverage);
        #endif
    }
    #else
        ShadowAccum = sunlightCol;
    #endif

    #ifdef shadowMap
        // Held items, unshadowed
        // if (isHand) ShadowAccum = sunlightCol * parallaxShadow;
    #endif

    // real cloud shadows, before shadowLum so shadowed ground gets the tint, SSS uses it too
    float cloudShade = 1.0;
    #ifdef realCloudShadows
        if (dot(ShadowAccum, vec3(1.0)) > 0.0 || sssAmount > 0.01) {
            vec3 cloudLightDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
            cloudShade = vcCloudShadow(worldPos + cameraPosition, cloudLightDir, 4);
        }
        ShadowAccum *= cloudShade;
    #endif

    float shadowLum = dot(ShadowAccum, vec3(0.2126, 0.7152, 0.0722));
    vec3 invShadowAccum = clamp(-ShadowAccum * Diffuse * lowSunDirect + vec3(0.4), vec3(0.0), vec3(1.0));


    //// Process Flux / Bounce Light ////
    float bounceAmount = 1.0;   // lit surfaces facing this spot, scales the bounce
    float canopyOpen   = 1.0;   // 1 = open sky above, 0 = canopy / overhang
    #if defined shadowMap && defined BounceLight && defined BounceRSM && defined bounceTemporal && !defined NETHER && !defined END
    {
        // smoothed bounce terms from last frame, reprojected, 4 nearest texels at the right depth
        float bm0   = 1.0 - smoothstep(0.0, 0.25, shadowLum * max(Diffuse, 0.0) * lowSunDirect);
        float shade = smoothstep(0.0, 0.1, bm0 * bm0 * lightSwapFade);
        if (!fromDH && !isHand && Depth >= 0.56 && shade > 0.0) {   // not the held item
            vec3  prevView = (gbufferPreviousModelView * vec4(worldPos + cameraPosition - previousCameraPosition, 1.0)).xyz;
            vec4  prevClip = gbufferPreviousProjection * vec4(prevView, 1.0);
            vec2  prevUV   = prevClip.xy / prevClip.w * 0.5 + 0.5;
            float expZ     = -prevView.z;
            ivec2 bs = bncSize();
            vec2  hf = clamp(prevUV, vec2(0.0), vec2(1.0)) * vec2(bs) - 0.5;
            ivec2 hb = ivec2(floor(hf));
            vec2  hw = hf - vec2(hb);
            vec3  sF = vec3(0.0); float sR = 0.0, sC = 0.0, sW = 0.0;
            for (int i = 0; i < 4; i++) {
                ivec2 o = ivec2(i & 1, i >> 1);
                vec4  v = texelFetch(bncHistSampler, clamp(hb + o, ivec2(0), bs - 1), 0);
                if (v.a <= 0.0 || any(isnan(v))) continue;
                float wb = (o.x == 1 ? hw.x : 1.0 - hw.x) * (o.y == 1 ? hw.y : 1.0 - hw.y) + 0.02;
                float w  = wb / (0.02 + abs(v.a - expZ) / max(expZ, 0.1));
                vec3 f; float r, c;
                bncUnpack(v, f, r, c);
                sF += f * w; sR += r * w; sC += c * w; sW += w;
            }
            // no on-screen test, newly visible parts take the nearest edge values
            if (sW > 0.0) {
                sF /= sW; sR /= sW; sC /= sW;
                flux = mix(vec3(1.0), sF, shade);
                // only adds, faces that catch bounced light get extra
                bounceAmount = 1.0 + bounceRealism * 0.6 * sR * shade;
                // less sky light under a canopy
                canopyOpen = 1.0 - canopyShade * clamp(sC, 0.0, 1.0) * shade;
            }
        }
    }
    #elif defined shadowMap && defined BounceLight && defined BounceRSM
    {
        // colour of the sunlit blocks around this spot, only the ones really near it in 3D
        // read from a point just in front of the face so every face of a block sees the same surroundings
        vec3  pW  = worldPos + mat3(gbufferModelViewInverse) * normal * 0.75;
        vec3  pS  = (shadowModelView * vec4(pW, 1.0)).xyz;   // that point, shadow view
        vec2  pc  = (shadowProjection * vec4(pS, 1.0)).xy;   // undistorted clip
        // not on DH terrain, only in shade, lit surfaces skip the search
        float bm0 = 1.0 - smoothstep(0.0, 0.25, shadowLum * max(Diffuse, 0.0) * lowSunDirect);
        bool  inMap = all(lessThan(abs(pc), vec2(0.97))) && !fromDH && bm0 * bm0 * lightSwapFade > 0.01;   // else the even bounce
        float R   = bounceRadius;
        float rClip = R * shadowProjection[0][0];
        vec3  cSum = vec3(0.0);
        float wSum = 0.0, gSum = 0.0;
        vec3  nS  = normalize(mat3(shadowModelView) * (mat3(gbufferModelViewInverse) * normal));   // this face
        // shared over each 2x2, every pixel takes a quarter of the samples and they swap through derivatives
        const int perPx = (bounceSamples + 3) / 4;
        const int nAll  = perPx * 4;
        ivec2 fq  = ivec2(gl_FragCoord.xy);
        int   qi  = (fq.x & 1) + 2 * (fq.y & 1);   // place in the 2x2
        vec2  qc  = vec2(fq >> 1) + 5.588238 * float(frameCounter & 63);   // one noise per 2x2
        float qn  = fract(52.9829189 * fract(dot(qc, vec2(0.06711056, 0.00583715))));
        float ang = qn * 6.2831853;
        const float golden = 2.39996323;
        float nTaken = 0.0, nCovered = 0.0;
        for (int k = 0; k < perPx; k++) {
            if (!inMap) break;
            int   i   = k * 4 + qi;
            float a   = ang + float(i) * golden;
            float u   = (float(i) + fract(qn * 7.31 + 0.5)) / float(nAll);
            nTaken += 1.0;
            vec2  off = vec2(cos(a), sin(a)) * sqrt(u) * rClip;   // even over the disk
            vec2  q   = pc + off;
            vec2  qd  = q * distort(q) * 0.5 + 0.5;   // distorted lookup
            if (any(lessThan(qd, vec2(0.0))) || any(greaterThan(qd, vec2(1.0)))) continue;
            vec2  sc1 = texture2D(shadowcolor1, qd).rg;
            vec3  vS  = (shadowProjectionInverse * vec4(q, (sc1.g * 2.0 - 1.0) * 6.0, 1.0)).xyz;
            // canopy, the first thing the sun hits is well above this spot
            nCovered += step(2.0, vS.z - pS.z);
            if (sc1.r > 0.5) continue;   // water
            float dist = length(vS - pS);
            float w   = 1.0 - (dist * dist) / (R * R);   // broad falloff, no single block dominates
            if (w <= 0.0) continue;   // far above or below
            // does light from there reach this face, it faces it and the sunlit surface sends light back toward the sun's side
            vec3  dn  = (pS - vS) / max(dist, 1e-3);
            float g   = max(dn.z, 0.0) * max(dot(nS, -dn), 0.0) / (1.0 + dist * dist * 0.25);
            vec3  col = texture2D(shadowcolor0, qd).rgb;
            cSum += col * w * (0.2 + 40.0 * g);   // colour mostly from what this face looks at
            wSum += w;
            gSum += w * g;
        }
        // gather the 2x2 through derivatives, check for junk from sky pixels
        {
            vec4  vA = vec4(cSum, wSum), vB = vec4(gSum, nTaken, nCovered, 0.0);
            float sx = ((fq.x & 1) == 0) ? 1.0 : -1.0, sy = ((fq.y & 1) == 0) ? 1.0 : -1.0;
            vec4  xA = vA + dFdx(vA) * sx, xB = vB + dFdx(vB) * sx;
            vec4  yA = vA + dFdy(vA) * sy, yB = vB + dFdy(vB) * sy;
            vec4  dA = xA + dFdy(xA) * sy, dB = xB + dFdy(xB) * sy;
            #define lwOk(A, B) (all(greaterThanEqual(A, vec4(-1e-4))) && B.x >= -1e-4 && B.y >= -1e-3 && B.y <= float(perPx) + 1e-3 && !any(isnan(A)) && !isnan(B.x))
            if (lwOk(xA, xB)) { vA += max(xA, 0.0); vB += max(xB, 0.0); }
            if (lwOk(yA, yB)) { vA += max(yA, 0.0); vB += max(yB, 0.0); }
            if (lwOk(dA, dB)) { vA += max(dA, 0.0); vB += max(dB, 0.0); }
            #undef lwOk
            cSum = vA.rgb; wSum = vA.a; gSum = vB.x; nTaken = vB.y; nCovered = clamp(vB.z, 0.0, vB.y);
        }
        float lumC = dot(cSum, vec3(0.2126, 0.7152, 0.0722));
        // neutral when no sunlit block is near
        flux = (wSum > 0.0 && lumC > 1e-5) ? mix(vec3(1.0), cSum / lumC, clamp(wSum * 12.0 / max(nTaken, 1.0), 0.0, 1.0)) : vec3(1.0);
        // bounced light reaching this face, 1 = shaded wall next to sunlit ground
        float received = clamp(gSum / (max(nTaken, 1.0) * 0.012), 0.0, 2.0);
        // only adds, shade keeps the full even bounce
        bounceAmount = inMap ? 1.0 + bounceRealism * 0.6 * received : 1.0;
        // less sky light under a closed canopy, forest floors darker than clearings
        canopyOpen = inMap ? 1.0 - canopyShade * clamp(nCovered / max(nTaken, 1.0), 0.0, 1.0) : 1.0;
    }
    #elif defined shadowMap
        #ifdef BounceLight
            vec3 c = vec3(0.0);
            float ang = fract(sin(dot(SampleCoords.xy, vec2(12.9898, 78.233))) * 43758.5) * 6.2831;
            vec2 d = vec2(cos(ang), sin(ang));
            const float g = 2.39996323;
            for (int i = 0; i < 3; i++) {
                float r = sqrt((float(i) + 0.5) / 3.0) * 0.08;
                c += texture2D(shadowcolor0, SampleCoords.xy + d * r).rgb;
                d = vec2(d.x * cos(g) - d.y * sin(g), d.x * sin(g) + d.y * cos(g));
            }
            flux = c / 3.0;
        #endif
    #endif

    const vec3 lumaWeights = vec3(0.2126, 0.7152, 0.0722);

    flux  = max(flux, vec3(0.0001));
    #if defined NETHER || defined END
        flux *= (1.0 - rainStrength * 0.88);
    #endif
    flux /= dot(lumaWeights, flux);
    #if defined NETHER || defined END
        if (Depth < 0.56) flux /= dot(lumaWeights, flux) + rainStrength * 0.5;
    #endif

    // sky ambient for this surface, shadowCol coloured by the real sky
    #if defined skyAmbient && !defined NETHER && !defined END
    vec3 ambSkyCol = mix(skyAmbientColor(mat3(gbufferModelViewInverse) * normal, shadowClear), rainAmbient * 0.90, rainT);
    #ifdef vibrantLook
    // Vibrant Look, keep the sky blue in the shade, not under rain
    {
        float aL = dot(ambSkyCol, vec3(0.2126, 0.7152, 0.0722));
        ambSkyCol = max(mix(vec3(aL), ambSkyCol, mix(1.45, 1.0, rainT)), 0.0);
    }
    #endif
    #else
    vec3 ambSkyCol = shadowCol;
    #endif

    // bounce keeps its own colour balance against shadowCol
    vec3 bounceLight = backLight(flux);
    bounceLight = mix(shadowCol, bounceLight, dot(lumaWeights, flux) + 0.5);
    bounceLight *= 0.55 * BounceLightStr * bounceAmount;

    float bounceLum = dot(bounceLight, lumaWeights);
    #if defined NETHER || defined END
       // bounceLight = mix(bounceLight, vec3(bounceLum), 0.9);
    #else
        bounceLight = mix(bounceLight, vec3(bounceLum), time[5]);

        float bounceNight = smoothstep(-0.08, 0.0, atmSunTrue.y);
        float bounceRain  = 1.0 - wxRain;
        bounceLight *= bounceNight * bounceRain;
    #endif

    float undergroundBlend = smoothstep(0.0, 1.0, pow(rawSkyLight, 0.5));

    #ifdef skyLightMap
        bounceLight = mix(ambientShadowColor, bounceLight, undergroundBlend);
    #endif

    //// Setup Ambient ////
    #if defined shadowMap && defined END
        float ambientStrength = ambientStr * 0.02;
    #elif defined shadowMap
        float ambientStrength = ambientStr * 0.09;
    #elif defined NETHER
        float ambientStrength = 0.14 * pow(ao, 0.42);
        ShadowAccum = vec3(0.5);
    #else
        float ambientStrength = 0.034 * pow(ao, 0.42);
        ShadowAccum = vec3(0.5);
    #endif

    //// Apply Lighting ////
    #ifdef shadowMap 
        vec3 ambientCol = bounceLight;
        #if defined END
            float lightStrength = lightStr * 8 * (1.0 - darknessFactor * 0.9) * lightSwapFade * lowSunDirect * pow(ao, 0.2);
        #else
            float lightStrength = lightStr * 11 * (1.0 - darknessFactor * 0.9) * lightSwapFade * lowSunDirect * pow(ao, 0.2);
        #endif

        // Material flags
        float isGrass = float(material > 0.025 && material < 0.04);

        if (isGrass == 1) Diffuse = mix(Diffuse, 0.3, distFactor);

        // originally an infinite term turned 0 * inf into NaN, which rendered black, so now SSS and specular are skipped instead. (fixes flashing black artifacts at sun/moon transition)
        bool directLit = lightStrength > 0.0;
        float beamHueFix  = sunElevation > 0.0 ? 1.0 - smoothstep(0.10, 0.25, sunElevation) : 0.0;
        vec3  beamTint    = mix(sunlightCol, vec3(dot(sunlightCol, vec3(0.2126, 0.7152, 0.0722))), beamHueFix);
        #ifdef vibrantLook
        // stronger, slightly warmer sun
        {
            float bL = dot(beamTint, vec3(0.2126, 0.7152, 0.0722));
            beamTint = max(mix(vec3(bL), beamTint, 1.15), 0.0) * 1.22;
        }
        #endif
        vec3 directBeam = directLit ? beamTint * Diffuse * ShadowAccum * lightMap.t * lightStrength * max(0.14, rainDirect) : vec3(0.0);
             directBeam *= mix(1.0, 0.9, distFactor); // Reduce direct light on distant terrain to balance with fog and prevent harsh edges

        vec3 finalShadow = directBeam;

        // Bounce mask, restrict bounce light to shadowed areas
        // faces the sun hasn't reached keep shade bounce
        float bounceMask = 1.0 - smoothstep(0.0, 0.25, shadowLum * max(Diffuse, 0.0) * lowSunDirect);
        bounceMask *= bounceMask * lightSwapFade;

        // Ambient components
        float ambientShadowFactor = mix(0.5, shadowFactor, undergroundBlend);
        vec3 flatAmbient   = pow(ambSkyCol, vec3(0.3)) * (1.0 - wxRain * 0.2) * undergroundBlend;
        vec3 shadowAmbient = ambSkyCol * 3.0 * invShadowAccum * (1.0 - wxRain * 0.7) * undergroundBlend;
        vec3 baseAmbient   = mix(flatAmbient, shadowAmbient, lightSwapFade) * canopyOpen;
        vec3 bounceAmbient = ambientStrength * ambientCol * ambientShadowFactor * bounceMask * mix(1.0, canopyOpen, 0.5);
        #ifdef vibrantLook
        // more sky in the shade, bounce a little stronger and more colourful
        baseAmbient *= 1.35;
        {
            float bL = dot(bounceAmbient, vec3(0.2126, 0.7152, 0.0722));
            bounceAmbient = max(mix(vec3(bL), bounceAmbient, 1.25), 0.0) * 1.15;
        }
        #endif

        // Sky/moon ambient
        vec3 nightAmbient = ambientShadowColor * 2.0 * atmNight * undergroundBlend;

        vec3 finalAmbient = (baseAmbient + bounceAmbient + nightAmbient) * 0.25 * pow(ao, 0.42) * textureAO;

        // Distance shadow transition (fade out of fake bouncelighting)
        //float distShadowDiffuse = mix(Diffuse, 1.0, isGrass); //Remove diffuse on grass with distance, not 'correct' but looks like artifacting otherwise
        finalAmbient = mix(finalAmbient, finalAmbient*distAmbient, distFactor * undergroundBlend);

        const float overcastStrength = 0.70;
        vec3 flatRain = rainAmbient * overcastStrength * lightMap.t * pow(ao, 0.42) * textureAO * undergroundBlend;
        finalAmbient = mix(finalAmbient, flatRain, rainScatter);

        // Underground ambient
        finalAmbient += vec3(0.025, 0.028, 0.035) * (1.0 - undergroundBlend) * pow(ao, 0.2) * textureAO * 5.0;

        // Subsurface scattering
        #ifdef shadowMap
            #ifdef SubsurfaceScattering
            if (directLit && sssAmount > 0.01 && iswater < 0.5 && isglass < 0.5 && material > 0.001 && !isHand) {
                vec3 viewDir  = normalize(-viewPos.xyz);
                vec3 lightDir = shadowLightPosition * 0.01;
                float VdotL   = dot(viewDir, lightDir);
                float NdotLs  = dot(normal, lightDir);

                vec3 sssContribution = vec3(0.0);

                #ifdef DISTANT_HORIZONS
                float sssCoverage = fromDH ? 0.0 : shadowCoverage;
                #else
                float sssCoverage = 1.0;
                #endif

                if (sssCoverage > 0.001) {
                    sssContribution = calculateSSS(worldPos, color, sunlightCol, sssAmount,
                                                VdotL, NdotLs, lightMap.t, IGN, distFactor);
                }

                #ifdef DISTANT_HORIZONS
                if (sssCoverage < 0.999) {
                    float skyLevel   = rawSkyLight * 16.0;
                    float canopyMask = clamp((skyLevel - (15.0 - dhSssDepth)) / dhSssDepth, 0.0, 1.0);
                    canopyMask *= canopyMask;

                    vec3 sssDH = vec3(0.0);
                    if (canopyMask > 0.01) {
                        sssDH = calculateSSS_DH(viewPos.xyz, normal, sunlightCol, sssAmount,
                                                lightMap.t, IGN, distFactor) * canopyMask;
                    }
                    sssContribution = mix(sssDH, sssContribution, sssCoverage);
                }
                #endif

                finalShadow += sssContribution * lightStrength * undergroundFix * cloudShade;
            }
            #endif
        #endif
        
        // PBR Specular
        vec3 specularBRDF = vec3(0.0);
        if (directLit && rainDirect * lightSwapFade > 0.0) {
            specularBRDF = cookTorranceGGXBRDF(color, specularMap, lightMap.t, sunlightCol);
            specularBRDF *= ShadowAccum * lightMap.t * lightStrength * rainDirect * lightSwapFade;
        }
        //specularBRDF *= mix(1.0, 0.8, distFactor);

        // Combine lighting
        diffuseLight = finalShadow + finalAmbient;
        color *= diffuseLight * diffuseWeight;

        #ifdef materialReflections
        // same ambient at the shadowed level
        vec3 shadowAmbientOpen = ambSkyCol * 3.0 * 0.4 * (1.0 - wxRain * 0.7) * undergroundBlend;
        vec3 ambientOpenDelta  = (lightSwapFade * (shadowAmbientOpen - shadowAmbient)
                               + ambientStrength * ambientCol * ambientShadowFactor * (lightSwapFade - bounceMask))
                               * 0.25 * pow(ao, 0.42) * textureAO;
        ambientOpenDelta = mix(ambientOpenDelta, ambientOpenDelta * distAmbient, distFactor * undergroundBlend);
        ambientOpenDelta *= 1.0 - rainScatter;
        openAmbient = (finalAmbient + max(ambientOpenDelta, vec3(0.0))) / max(pow(ao, 0.42) * textureAO, 0.05);
        #endif

        // Add specular on top of lit surface
        color += specularBRDF;

        // Reflected water caustics, light bouncing off water onto surfaces
        #ifdef reflectedCaustics
        if (directLit && rainDirect * lightSwapFade > 0.0)
        {
            vec3 sunDirWorld = normalize(mat3(gbufferModelViewInverse) * (shadowLightPosition * 0.01));
            vec3 reflCaust = reflectedWaterCaustics(
                worldPos, worldNormal, sunDirWorld,
                pow(lightMap.t, 0.5), iswater, shadowLum, causticTimeFactor
            );
            reflCaust *= sunlightCol * lightSwapFade * lowSunDirect * rainDirect;
            if (!directLit) reflCaust = vec3(0.0);
            diffuseLight += reflCaust;
            color.rgb += albedo * reflCaust * diffuseWeight;
        }
        #endif

        // Emission
        #ifdef materialEmission
            float emissionStr = mix(0.05, 0.6, torchFactor) + (1.0 - lightMap.t) * 0.5;
            emissionStr = clamp(emissionStr, 0.0, 1.0);
            color += albedo * emission * emissionStr * emissionStrength * 0.075;
        #endif
    #elif defined NETHER
        float lightStrength = lightStr;
        vec3 ambientCol = bounceLight * (1.0 - rainStrength * 0.55);
             diffuseLight = Diffuse * ShadowAccum * clamp(pow(lightMap.t, 4.0), 0.24, 1.0) * lightStrength * (1.0 - rainStrength * 0.2) + ambientStrength * ambientCol;
             color *= diffuseLight * diffuseWeight;
             openAmbient = ambientStrength * ambientCol;
    #else
        float lightStrength = lightStr;
        vec3 ambientCol = bounceLight;
             diffuseLight = Diffuse * ShadowAccum * clamp(pow(lightMap.t, 4.0), 0.24, 1.0) * lightStrength * (1.0 - rainStrength * 0.2) + ambientStrength * ambientCol * pow(shadowFactor, 2.0);
             color *= diffuseLight * diffuseWeight;
             openAmbient = ambientStrength * ambientCol * pow(shadowFactor, 2.0);
    #endif

    #ifdef skyLightMap
        color *= lightMap.t;
        diffuseLight *= lightMap.t;
    #endif

    //// Block Light ////
    #ifdef torchLightMap
        color += torchTotal * textureAO * diffuseWeight;
        diffuseLight += finalBlockLightColor * torchIntensity * textureAO;
    #endif

    //// Lightning flash ////
    #ifdef lightningFlashFx
    {
        vec3 flashLight = lightningSurfaceLight(worldPos, normalize(worldNormal), rawSkyLight) * textureAO;
        color        += albedo * flashLight * diffuseWeight;
        diffuseLight += flashLight;
    }
    #endif

    //// Material reflection environment ////
    vec3 albedoQ = floor(clamp(albedo, 0.0, 1.0) * 255.0 + 0.5);
    vec3 envMiss = vec3(0.0);
    #if defined materialReflections && defined hardcodedMetals
    if (material > 0.0 && (specularMap.r > 0.0 || specularMap.g > 0.0)) {
        LabMaterial pbr = decodeLabPBR(specularMap, albedoQ / 255.0, rawSkyLight, biomeWetness);
        vec3  Vv   = -normalize(viewPos.xyz);
        float NoVe = max(dot(normal, Vv), 1e-4);
        vec3  envE = specularAlbedo(pbr, NoVe);

        vec3 localRad = min(diffuseLight, vec3(16.0));
        envMiss = localRad;
        #if !defined NETHER && !defined END
        {
            float reflSkyAccess = clamp((rawSkyLight - 2.0 / 16.0) * 1.14285714286, 0.0, 1.0);
            vec3  R      = specularDominantDir(normal, reflect(-Vv, normal), pbr.roughness);
            vec3  RWorld = normalize(mat3(gbufferModelViewInverse) * R);
            vec3  Nw     = normalize(worldNormal);
            float roughBlend = smoothstep(0.1, 0.7, pbr.roughness);
            vec3  envMoonDir = normalize(mat3(gbufferModelViewInverse) * moonPosition);

            // Sky
            vec3 skyDir = normalize(vec3(RWorld.x, max(RWorld.y, 0.02), RWorld.z));
            vec3 skyR   = atmSky(colortex15, vec2(viewWidth, viewHeight), skyDir, atmSunTrue);
                 skyR   = atmSkyFinish(skyR, skyDir, atmSunTrue, envMoonDir);

                 skyR  += lightningSky(skyDir);
            vec3 skyAvg = mix(atmAmb, skyR, wxRain);

            skyAvg *= clamp(openAmbient / max(skyAvg, vec3(1e-4)), vec3(0.02), vec3(20.0));

            // ground below the horizon
            vec3 groundRad = reflGroundAlbedo * (sunlightCol * sunlightCol * max(atmSunDir.y, 0.0) / PI
                                                   * lightStr * 11.0 * lightSwapFade * lowSunDirect * max(0.14, rainDirect)
                                                   + skyAvg);

            vec3 envSmooth = mix(groundRad, skyR,   smoothstep(-0.08, 0.08, RWorld.y));
            vec3 envRough  = mix(groundRad, skyAvg, clamp(0.5 + 0.5 * Nw.y, 0.0, 1.0));
            vec3 envOpen   = mix(envSmooth, envRough, roughBlend);
                 // specular occlusion from AO
                 envOpen  *= pow(ao, 0.42) * textureAO;

            envMiss = mix(localRad, envOpen, reflSkyAccess * reflSkyAccess);
        }
        #endif
        envMiss = max(envMiss, vec3(0.0));

        color += envMiss * envE * isMetal;
    }
    #endif

    //// Lava + Powdered Snow Fog ////
    float blockFog = clamp(pow(length(worldPos.xz) / 5.0, 0.5), 0.0, 1.0);
    if (isEyeInWater == 2) color.rgb = mix(color.rgb, vec3(1.0, 0.15, 0.0), blockFog);
    if (isEyeInWater == 3) color.rgb = mix(color.rgb, vec3(0.5, 0.6, 0.8), blockFog * 2.0);

    // a NaN, inf or negative colour here turned into black splotches under water (the blur in composite2 spreads it)
    // NaN fails every comparison so this catches it, a dim albedo for one frame isn't visible
    if (!(all(lessThan(abs(color), vec3(1e20))) && min(color.r, min(color.g, color.b)) >= 0.0)) {
        color = (all(lessThan(abs(albedo), vec3(1e20))) ? clamp(albedo, 0.0, 1.0) : vec3(0.0)) * 0.05;
    }

#ifdef materialReflections
/* DRAWBUFFERS:04 */
    gl_FragData[0] = vec4(color, 1.0);
    #ifdef hardcodedMetals
    gl_FragData[1] = vec4(envMiss, albedoQ.r * 65536.0 + albedoQ.g * 256.0 + albedoQ.b);
    #else
    gl_FragData[1] = vec4(openAmbient, albedoQ.r * 65536.0 + albedoQ.g * 256.0 + albedoQ.b);
    #endif
#else
/* DRAWBUFFERS:0 */
    gl_FragData[0] = vec4(color, 1.0);
#endif
}
