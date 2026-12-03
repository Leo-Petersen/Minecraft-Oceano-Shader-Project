// Half res volumetric sun shafts, composited in composite.fsh
layout(local_size_x = 16, local_size_y = 16) in;
const vec2 workGroupsRender = vec2(0.5, 0.5);

#include "/lib/settings.glsl"

uniform sampler2D depthtex0;
#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
uniform mat4 dhProjectionInverse;
#endif
uniform sampler2DShadow shadowtex1;
uniform sampler2D noisetex;

uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;

uniform vec3 cameraPosition;
uniform vec3 shadowLightPosition;

uniform float viewWidth;
uniform float viewHeight;
uniform float eyeAltitude;
uniform float rainStrength;
uniform float frameTimeCounter;

uniform int frameCounter;
uniform int isEyeInWater;

layout(rgba16f) writeonly uniform image2D fog_img;

#ifdef volumetricLight
#include "/lib/time.glsl"
const vec3 viewVector = vec3(0.0, 0.0, 1.0);
#include "/lib/waterBump.glsl"
#include "/lib/cloudShadow.glsl"
#define VOLFOG_MARCH
#include "/lib/volFog.glsl"
#endif

void main() {
#ifdef volumetricLight
    ivec2 lp   = ivec2(gl_GlobalInvocationID.xy);
    ivec2 size = imageSize(fog_img);
    if (any(greaterThanEqual(lp, size))) return;

    // full res pixel this texel stands for, the upsample uses the same one
    ivec2 src    = min(lp * 2 + 1, ivec2(viewWidth, viewHeight) - 1);
    float sceneZ = volFogViewZ(src);   // 1e6 for sky

    // Interleaved gradient noise, shifted every frame for TAA
    vec2 noisePos = vec2(lp);
    #ifdef TAA
    noisePos += 5.588238 * float(frameCounter & 63);
    #endif
    float dither = fract(52.9829189 * fract(dot(noisePos, vec2(0.06711056, 0.00583715))));

    vec2 uv = (vec2(src) + 0.5) / vec2(viewWidth, viewHeight);
    // sky only needs the cloud rays, the shadow map shafts there are never seen
    vec2 shafts       = sceneZ >= 1e6 ? vec2(0.0, 1.0) : volFogMarch(uv, sceneZ, dither);
    vec2 cloudRayData = volFogCloudRays(uv, sceneZ, dither);
    imageStore(fog_img, lp, vec4(shafts, cloudRayData));
#endif
}
