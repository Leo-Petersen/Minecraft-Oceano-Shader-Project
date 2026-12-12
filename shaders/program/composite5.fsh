#extension GL_ARB_shader_texture_lod : enable

varying vec2 texcoord;

uniform float viewWidth;
uniform float viewHeight;

uniform sampler2D colortex0;
uniform sampler2D depthtex0;

#include "/lib/settings.glsl"

//TAA//
#ifdef TAA
float Depth = texture2D(depthtex0, rsScreenTap(texcoord)).r;
#include "/lib/taa.glsl"
#elif defined RENDER_SCALED

// TAA off, just a Catmull-Rom upscale of the rendered region
vec3 rsUpscale(vec2 uv) {
	vec2 res = vec2(viewWidth, viewHeight);
	vec2 samplePos = uv * res;
	vec2 tc1 = floor(samplePos - 0.5) + 0.5;
	vec2 f   = samplePos - tc1;

	vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
	vec2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
	vec2 w2 = f * (0.5 + f * (2.0 - 1.5 * f));
	vec2 w3 = f * f * (-0.5 + 0.5 * f);

	vec2 w12  = w1 + w2;
	vec2 tc0  = (tc1 - 1.0) / res;
	vec2 tc3  = (tc1 + 2.0) / res;
	vec2 tc12 = (tc1 + w2 / w12) / res;

	vec3 c = vec3(0.0);
	c += texture2DLod(colortex0, rsClampBuf(vec2(tc12.x, tc0.y )), 0).rgb * (w12.x * w0.y );
	c += texture2DLod(colortex0, rsClampBuf(vec2(tc0.x,  tc12.y)), 0).rgb * (w0.x  * w12.y);
	c += texture2DLod(colortex0, rsClampBuf(vec2(tc12.x, tc12.y)), 0).rgb * (w12.x * w12.y);
	c += texture2DLod(colortex0, rsClampBuf(vec2(tc3.x,  tc12.y)), 0).rgb * (w3.x  * w12.y);
	c += texture2DLod(colortex0, rsClampBuf(vec2(tc12.x, tc3.y )), 0).rgb * (w12.x * w3.y );
	float wSum = w12.x * w0.y + w0.x * w12.y + w12.x * w12.y + w3.x * w12.y + w12.x * w3.y;
	return max(c / wSum, 0.0);
}

void main(){
	vec3 color = rsUpscale(rsToBuffer(texcoord));

/*DRAWBUFFERS:0*/
	gl_FragData[0] = vec4(color,1.0);
}

#else

void main(){
	vec3 color = texture2DLod(colortex0,texcoord.xy,0).rgb;

/*DRAWBUFFERS:0*/
	gl_FragData[0] = vec4(color,1.0);
	
}
#endif
