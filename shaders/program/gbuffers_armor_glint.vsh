#include "/lib/settings.glsl"

varying vec2 texcoord;
varying vec3 viewNormal;
varying vec4 glcolor;

#if defined TAA || defined RENDER_SCALED
#include "/lib/jitter.glsl"
#endif

void main() {
    viewNormal = normalize(gl_NormalMatrix*gl_Normal);
	gl_Position = ftransform();
	#ifdef TAA
	gl_Position.xy = taaJitter(gl_Position.xy,gl_Position.w);
	#endif
	#ifdef RENDER_SCALED
	gl_Position.xy = rsScaleClip(gl_Position.xy, gl_Position.w);
	#endif
	
	texcoord = gl_MultiTexCoord0.st;
	glcolor = gl_Color;
}
