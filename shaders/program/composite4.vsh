#include "/lib/settings.glsl"

#ifdef RENDER_SCALED
uniform float viewWidth;
uniform float viewHeight;
#endif

varying vec2 texcoord;

void main() {
    gl_Position = ftransform();
    #ifdef RENDER_SCALED
    gl_Position.xy = rsScaleClip(gl_Position.xy, gl_Position.w);   // only the rendered region
    #endif
    texcoord = gl_MultiTexCoord0.xy;
    #ifdef RENDER_SCALED
    texcoord.xy *= rsScale;   // buffer uv
    #endif
}
