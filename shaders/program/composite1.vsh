
varying vec2 texcoord;

uniform mat4 gbufferModelViewInverse;

#include "/lib/settings.glsl"
#define atmWantCloudAmb
#include "/lib/atmFrame.glsl"

void main(){
	gl_Position = ftransform();
	#ifdef RENDER_SCALED
	gl_Position.xy = rsScaleClip(gl_Position.xy, gl_Position.w);   // only the rendered region
	#endif

	texcoord = gl_MultiTexCoord0.xy;	
	#ifdef RENDER_SCALED
	texcoord.xy *= rsScale;   // buffer uv
	#endif

	computeAtmFrame(true);
}
