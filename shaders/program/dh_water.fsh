
uniform sampler2D texture;
uniform sampler2D lightmap;
uniform sampler2D colortex2;
uniform sampler2D depthtex1;
uniform sampler2D noisetex;

uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;

uniform float viewWidth, viewHeight, far, frameTimeCounter, rainStrength, nightVision, darknessLightFactor;
uniform int isEyeInWater;
uniform vec3 sunPosition;
uniform vec3 cameraPosition;

varying float material;
varying float dist;
varying vec2  lmcoord;
varying vec2  texcoord;
varying vec3  viewNormal;
varying vec3  wpos;
varying vec4  glcolor;
varying mat3  tbnMatrix;

vec3 atmSunTrue = normalize(mat3(gbufferModelViewInverse) * sunPosition);

#include "/lib/settings.glsl"
#include "/lib/encode.glsl"
#include "/lib/waterBump.glsl"
#include "/lib/time.glsl"
#include "/lib/lightCol.glsl"
#include "/lib/sharedLighting.glsl"

float Bayer2(vec2 a) { a = floor(a); return fract(dot(a, vec2(0.5, a.y * 0.75))); }
float Bayer4(vec2 a)  { return Bayer2(0.5 * a) * 0.25 + Bayer2(a); }
float Bayer8(vec2 a)  { return Bayer4(0.5 * a) * 0.25 + Bayer2(a); }


void main() {
    RS_FRAG_CULL
    vec2 uv = gl_FragCoord.xy / vec2(viewWidth, viewHeight);

    if (texture2D(depthtex1, uv).r < 1.0) discard;

    // Same surface model as gbuffers_water
    vec4 color = vec4(0.0);
    if (isEyeInWater >= 1) {
        float skylightMap = texture2D(colortex2, texcoord).t;
        skylightMap = clamp(skylightMap, min_skyLightMap, 1.0);
        skylightMap = pow(skylightMap, 0.1);
        float transparencyFactor = 0.35 * getTransparencyFactor() * skylightMap;

        #ifdef Reflections
        float waterTransparency = 0.0;
        #else
        float waterTransparency = 0.7;
        #endif

        color = texture2D(texture, texcoord) * glcolor * texture2D(lightmap, lmcoord);
        color.a   *= (waterTransparency + 0.6);
        color.rgb *= transparencyFactor;
    }

    // same waves as gbuffers_water, always the bilinear ones this far out
    waveViewDist = dist;
    vec4  surf = waveSurfaceBilinear(wpos.xz);
    vec3  faceWorldN = mat3(gbufferModelViewInverse) * viewNormal;
    vec3  waveN = waveNormalFromSlope(surf.xy * waveSteepAt(dist));
    if (faceWorldN.y < 0.0) waveN = -waveN;
    vec3  waterViewN = abs(faceWorldN.y) > 0.5 ? normalize(mat3(gbufferModelView) * waveN) : viewNormal;

    float waveHeight01 = faceWorldN.y > 0.5 ? clamp(surf.z / (8.0 * waveSigma) + 0.5, 0.0, 1.0) : 0.5;
    float waveGlow = faceWorldN.y > 0.5 ? waveGlowLean(surf, wpos - cameraPosition) : 0.5;
    vec4 normalTangentSpace = vec4(waterViewN * 0.5 + 0.5, wavePackHeightGlow(waveHeight01, waveGlow));

    float dither  = Bayer8(gl_FragCoord.xy);
    float minDist = (dither - 0.75) * 16.0 + far;
    if (dist <= minDist) discard;

/* DRAWBUFFERS:01253 */
    gl_FragData[0] = color;
    gl_FragData[1] = vec4(encodeNormal(viewNormal), 0.0, 1.0);
    gl_FragData[2] = vec4(lmcoord, material, 1.0);
    gl_FragData[3] = normalTangentSpace;
    gl_FragData[4] = vec4(vec3(0.0), 0.5);
}