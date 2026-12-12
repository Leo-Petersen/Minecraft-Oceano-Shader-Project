#include "/lib/settings.glsl"

varying vec2 lmcoord;
varying vec4 glcolor;

#if defined TAA || defined RENDER_SCALED
#include "/lib/jitter.glsl"
#endif

void main() {
	gl_Position = ftransform();
	#ifdef TAA
	gl_Position.xy = taaJitter(gl_Position.xy,gl_Position.w);
	#endif
	#ifdef RENDER_SCALED
	gl_Position.xy = rsScaleClip(gl_Position.xy, gl_Position.w);
	#endif
	lmcoord  = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
	glcolor = gl_Color;
}
