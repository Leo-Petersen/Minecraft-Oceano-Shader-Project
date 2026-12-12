
#include "/lib/settings.glsl"
#ifdef RENDER_SCALED
uniform float viewWidth;
uniform float viewHeight;
#endif

uniform sampler2D lightmap;

varying vec2 lmcoord;
varying vec4 glcolor;

void main() {
	RS_FRAG_CULL
	vec4 color = glcolor;
	color *= texture2D(lightmap, lmcoord);
	//color.a = .6;

/* RENDERTARGETS: 0 */
	gl_FragData[0] = color; //gcolor
}
