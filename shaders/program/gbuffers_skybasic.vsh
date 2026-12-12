#include "/lib/settings.glsl"



#if defined TAA || defined RENDER_SCALED
#include "/lib/jitter.glsl"
#endif

void main() {
	gl_Position = ftransform();
	gl_FogFragCoord = gl_Position.z;

	#ifdef TAA
	gl_Position.xy = taaJitter(gl_Position.xy,gl_Position.w);
	#endif
	#ifdef RENDER_SCALED
	gl_Position.xy = rsScaleClip(gl_Position.xy, gl_Position.w);
	#endif


	


}
