// Volumetric fog march, half res, resolved in composite1.csh, applied in composite3
layout(local_size_x = 16, local_size_y = 16) in;
#include "/lib/settings.glsl"
#ifdef RENDER_SCALED
const vec2 workGroupsRender = vec2(RS_WG_FOG, RS_WG_FOG);
#else
const vec2 workGroupsRender = vec2(volFogScale, volFogScale);
#endif

uniform sampler2D depthtex0;
#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
uniform mat4 dhProjectionInverse;
#endif
uniform sampler2DShadow shadowtex1;
uniform sampler2D noisetex;
uniform sampler2D colortex14;   // transmittance + multiple scattering LUTs
uniform sampler2D colortex15;   // sky-view LUT

uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;

uniform vec3 cameraPosition;
uniform vec3 shadowLightPosition;
uniform vec3 sunPosition;

uniform float viewWidth;
uniform float viewHeight;
uniform float eyeAltitude;
uniform float rainStrength;
uniform float wetness;
uniform float frameTimeCounter;
uniform float far;

uniform int frameCounter;
uniform int isEyeInWater;
uniform ivec2 eyeBrightnessSmooth;

#if defined shadowMap && defined BounceLight && defined BounceRSM && defined bounceTemporal
// bounce light terms, bounceTerms.glsl
#define BNC_COMPUTE
uniform sampler2D depthtex1;
uniform sampler2D colortex1;
uniform sampler2D shadowcolor0;
uniform sampler2D shadowcolor1;
uniform sampler2D bncHistSampler;
uniform mat4 shadowProjectionInverse;
uniform mat4 gbufferPreviousModelView;
uniform mat4 gbufferPreviousProjection;
uniform vec3 previousCameraPosition;
layout(rgba32f) writeonly uniform image2D bncCur_img;
#include "/lib/encode.glsl"
#include "/lib/bounceTerms.glsl"
#endif

layout(rgba16f) writeonly uniform image2D fog_img;   // in-scatter
layout(rgba16f) writeonly uniform image2D fogT_img;   // transmittance

#ifdef volumetricLight
#include "/lib/time.glsl"
const vec3 viewVector = vec3(0.0, 0.0, 1.0);
#include "/lib/waterBump.glsl"
#include "/lib/atmosphereLUT.glsl"
#include "/lib/atmMedium.glsl"
#include "/lib/cloudShadow.glsl"
#define VOLFOG_MARCH
#include "/lib/volFog.glsl"
#endif

void main() {
#ifdef BNC_COMPUTE
    {
        ivec2 blp = ivec2(gl_GlobalInvocationID.xy);
        if (all(lessThan(blp, bncSize()))) bncCompute(blp);
    }
#endif
#ifdef volumetricLight
    ivec2 lp   = ivec2(gl_GlobalInvocationID.xy);
    ivec2 size = volFogSize();
    if (any(greaterThanEqual(lp, size))) return;

    // full res pixel this texel stands for
    ivec2 src    = volFogSrc(lp);
    float sceneZ = volFogViewZ(src);   // 1e6 for sky
    vec2  uv     = rsToScreen((vec2(src) + 0.5) / vec2(viewWidth, viewHeight));   // screen uv

    // IGN, shifted every frame
    vec2 noisePos = vec2(lp) + 5.588238 * float(frameCounter & 63);
    float dither  = fract(52.9829189 * fract(dot(noisePos, vec2(0.06711056, 0.00583715))));

    vec3 S = vec3(0.0);
    vec3 T = vec3(1.0);
    float skyDim = 1.0;

    #ifdef realCloudShadows
    vcWxInit();
    #endif

    if (isEyeInWater == 1) {
        // underwater sun shafts with caustics
        if (sceneZ < 1e5) S = vec3(volFogMarchWater(uv, sceneZ, dither).r);
    } else if (isEyeInWater == 0) {
        vec3  sunDir   = normalize(mat3(gbufferModelViewInverse) * sunPosition);
        vec3  lightDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
        // no sky light in caves
        float skyGate  = smoothstep(0.03, 0.55, float(eyeBrightnessSmooth.y) / 240.0);
        amSetup(colortex14, colortex15, vec2(viewWidth, viewHeight), sunDir, lightDir, skyGate);
        volFogMarchAir(uv, sceneZ, dither, S, T, skyDim);
    }

    // bad samples stick in the history
    if (any(isnan(S)) || any(isinf(S))) S = vec3(0.0);
    if (any(isnan(T)) || any(isinf(T))) T = vec3(1.0);

    // view depth in alpha, sky = 60000
    imageStore(fog_img,  lp, vec4(S, (sceneZ >= 1e5) ? 60000.0 : min(sceneZ, 54000.0)));
    imageStore(fogT_img, lp, vec4(clamp(T, 0.0, 1.0), skyDim));
#endif
}
