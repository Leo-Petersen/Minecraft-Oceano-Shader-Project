uniform int frameCounter;

uniform float viewWidth;
uniform float viewHeight;

#include "/lib/jitterSeq.glsl"

// offset in rendered pixels, so it stays half a pixel at any render scale
vec2 taaJitter(vec2 coord, float w){
    #ifdef RENDER_SCALED
    return taaJitterOffset(frameCounter) * (w / rsSize) + coord;
    #else
    return taaJitterOffset(frameCounter) * (w / vec2(viewWidth, viewHeight)) + coord;
    #endif
}
