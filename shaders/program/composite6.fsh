// Just read the finished level 1 tile and add it to the scene

varying vec2 texcoord;

uniform sampler2D colortex0;
uniform sampler2D colortex8;

#include "/lib/settings.glsl"
#include "/lib/bloom.glsl"

#ifdef RENDER_SCALED
// Sharpening after the upsample, RCAS from AMD FSR 1
// done on c / (1 + c) since it wants 0..1, then mapped back
vec3 rcasLoad(ivec2 p, ivec2 maxP) {
    vec3 c = max(texelFetch(colortex0, clamp(p, ivec2(0), maxP), 0).rgb, 0.0);
    return c / (1.0 + c);
}
vec3 rcas(vec3 eHDR) {
    if (max(eHDR.r, max(eHDR.g, eHDR.b)) > 1000.0) return eHDR;   // too bright for the 0..1 mapping
    ivec2 p    = ivec2(gl_FragCoord.xy);
    ivec2 maxP = ivec2(viewWidth, viewHeight) - 1;
    vec3 b = rcasLoad(p + ivec2( 0, 1), maxP);
    vec3 d = rcasLoad(p + ivec2(-1, 0), maxP);
    vec3 f = rcasLoad(p + ivec2( 1, 0), maxP);
    vec3 h = rcasLoad(p + ivec2( 0,-1), maxP);
    vec3 e = max(eHDR, 0.0); e /= 1.0 + e;

    vec3 mn4 = min(min(b, d), min(f, h));
    vec3 mx4 = max(max(b, d), max(f, h));
    // largest negative lobe that won't clip the result past the neighbourhood
    vec3 hitMin = min(mn4, e) / (4.0 * mx4 + 1e-5);
    vec3 hitMax = (1.0 - max(mx4, e)) / (4.0 * mn4 - 4.0 - 1e-5);
    vec3 lobeRGB = max(-hitMin, hitMax);
    float lobe = max(-0.1875, min(max(lobeRGB.r, max(lobeRGB.g, lobeRGB.b)), 0.0)) * upscaleSharpness;

    vec3 c = (lobe * (b + d + f + h) + e) / (4.0 * lobe + 1.0);
    c = clamp(c, 0.0, 0.99995);
    return c / (1.0 - c);
}
#endif

void main() {
    vec3 color = texture2D(colortex0, texcoord).rgb;
    #ifdef RENDER_SCALED
    if (upscaleSharpness > 0.0) color = rcas(color);
    #endif

    #ifdef bloom
        vec2 buf = vec2(viewWidth, viewHeight);
        vec2 off = vec2(bloomLevelOffset(1));
        vec2 sz  = vec2(bloomLevelSize(1));
        vec2 uv  = (off + texcoord * sz) / buf;
        uv = clamp(uv, (off + 0.5) / buf, (off + sz - 0.5) / buf);
        color += textureLod(colortex8, uv, 0.0).rgb * bloomStrength;
    #endif

    /* DRAWBUFFERS:0 */
    gl_FragData[0] = vec4(color, 1.0);
}
