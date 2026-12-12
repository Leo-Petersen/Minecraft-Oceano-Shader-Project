// Auto Exposure //
// average frame brightness, eased like eyes adjusting, read by final.fsh
layout(local_size_x = 16, local_size_y = 16) in;
const ivec3 workGroups = ivec3(1, 1, 1);

#include "/lib/settings.glsl"

uniform sampler2D colortex0;
#ifndef AM_SAMPLER_DECLARED
#define AM_SAMPLER_DECLARED
uniform sampler2D amSampler;   // am_img, texel 24 = exposure
#endif
uniform float viewWidth;
uniform float viewHeight;
uniform float frameTime;
#if defined DOF && defined RENDER_SCALED
uniform sampler2D depthtex0;
#endif

layout(rgba32f) uniform image2D am_img;

shared float sLog[256];
shared float sW[256];

void main() {
#if defined DOF && defined RENDER_SCALED
    // centre depth for the DOF focus, what centerDepthSmooth does but at the middle of the rendered region
    // eased with a 1 s half life like Iris' default centerDepthHalflife
    if (gl_LocalInvocationIndex == 0u) {
        float zNow = texelFetch(depthtex0, ivec2(rsSize * 0.5), 0).r;
        vec2  prevZ = texelFetch(amSampler, ivec2(25, 0), 0).rg;
        float zOut  = prevZ.g > 0.5 ? mix(zNow, prevZ.r, exp2(-clamp(frameTime, 0.0, 1.0) / 1.0)) : zNow;
        imageStore(am_img, ivec2(25, 0), vec4(zOut, 1.0, 0.0, 0.0));
    }
#endif
#ifdef autoExposure
    uint  id = gl_LocalInvocationIndex;
    vec2  px = 1.0 / vec2(viewWidth, viewHeight);
    float lsum = 0.0, wsum = 0.0;

    // 32 x 16 grid, 2 cells per thread, small box blur each
    for (uint k = 0u; k < 2u; k++) {
        uint  cell = id * 2u + k;
        vec2  uv   = (vec2(cell % 32u, cell / 32u) + 0.5) / vec2(32.0, 16.0);
        vec3  c    = textureLod(colortex0, uv + px * vec2(-1.5, -1.5), 0.0).rgb
                   + textureLod(colortex0, uv + px * vec2( 1.5, -1.5), 0.0).rgb
                   + textureLod(colortex0, uv + px * vec2(-1.5,  1.5), 0.0).rgb
                   + textureLod(colortex0, uv + px * vec2( 1.5,  1.5), 0.0).rgb;
        float L    = dot(c * 0.25, vec3(0.2126, 0.7152, 0.0722));
        // centre counts most
        vec2  d    = (uv - 0.5) * vec2(2.0, 2.0);
        float w    = exp(-dot(d, d) * 1.2);
        lsum += log2(clamp(L, 1e-4, 64.0)) * w;
        wsum += w;
    }
    sLog[id] = lsum; sW[id] = wsum;
    barrier();
    for (uint s = 128u; s > 0u; s >>= 1u) {
        if (id < s) { sLog[id] += sLog[id + s]; sW[id] += sW[id + s]; }
        barrier();
    }

    if (id == 0u) {
        float avgLog = sLog[0] / sW[0];   // log2 average brightness

        // normal daytime (~0.2) stays as is within half a stop, darker scenes up to +1 stop, bright ones a little darker
        float ev  = log2(0.2) - avgLog;
        ev  = sign(ev) * max(abs(ev) - 0.5, 0.0) * 0.6;
        float target = clamp(ev, -0.6, 1.0);

        vec2  prev = texelFetch(amSampler, ivec2(24, 0), 0).rg;
        float cur  = prev.g > 0.5 ? prev.r : target;   // first frame
        // adjusts to bright faster than to dark
        float speed = target < cur ? 2.5 : 1.0;
        cur += (target - cur) * (1.0 - exp(-clamp(frameTime, 0.0, 0.25) * speed));
        imageStore(am_img, ivec2(24, 0), vec4(cur, 1.0, 0.0, 0.0));
    }
#endif
}
