


varying vec2 texcoord;

uniform mat4 gbufferModelViewInverse;

#include "/lib/settings.glsl"
#include "/lib/atmFrame.glsl"

void main() {


	gl_Position = ftransform();
	#ifdef RENDER_SCALED
	gl_Position.xy = rsScaleClip(gl_Position.xy, gl_Position.w);   // only the rendered region
	#endif

	texcoord.xy = gl_MultiTexCoord0.st;
	#ifdef RENDER_SCALED
	texcoord.xy *= rsScale;   // buffer uv
	#endif

	computeAtmFrame(false);
}
