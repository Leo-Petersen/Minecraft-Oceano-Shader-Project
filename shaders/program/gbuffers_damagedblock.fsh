
#include "/lib/settings.glsl"
#ifdef RENDER_SCALED
uniform float viewWidth;
uniform float viewHeight;
#endif
#include "/lib/encode.glsl"

uniform sampler2D texture;

varying vec2 texcoord;
varying vec3 viewNormal;
varying vec4 glcolor;

void main() {
	RS_FRAG_CULL
	vec4 color = texture2D(texture, texcoord)*glcolor; //*glcolor
	
/* DRAWBUFFERS:01 */
	gl_FragData[0] = color; //gcolor
	gl_FragData[1] = vec4(encodeNormal(viewNormal), 1, 1);
}
