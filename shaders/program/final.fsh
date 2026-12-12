
#include "/lib/settings.glsl"

/*
const int colortex0Format = R11F_G11F_B10F;
*/
#ifdef purkinjeShift
const bool colortex0MipmapEnabled = true; // for the Purkinje adaptation
#endif

uniform sampler2D noisetex;
uniform sampler2D depthtex2;

uniform mat4 gbufferProjectionInverse;

uniform float aspectRatio;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float blindness;
uniform float darknessFactor;
uniform float darknessLightFactor;
uniform float centerDepthSmooth;

uniform sampler2D colortex0; //.rgb = color
#ifdef autoExposure
#ifndef AM_SAMPLER_DECLARED
#define AM_SAMPLER_DECLARED
uniform sampler2D amSampler;   // am_img, texel 24 = exposure
#endif
#endif
uniform sampler2D depthtex0;

#ifdef RENDER_SCALED
uniform float viewWidth;
uniform float viewHeight;
#ifdef DOF
// Iris' centerDepthSmooth reads the middle of the depth buffer, that's not the middle of the screen anymore
// so composite6_i.csh keeps a smoothed centre depth in am_img texel 25
#ifndef AM_SAMPLER_DECLARED
#define AM_SAMPLER_DECLARED
uniform sampler2D amSampler;
#endif
#define dofFocusDepth texelFetch(amSampler, ivec2(25, 0), 0).r
#endif
#else
#define dofFocusDepth centerDepthSmooth
#endif

varying vec2 texcoord;

// depth is still at render res here, colortex0 is full res
float Depth = texture2D(depthtex0, rsScreenTap(texcoord)).r;

#ifdef tonemapSaturation
vec3 luminance(vec3 color, float str) {
    const vec3 lw = vec3(0.2126, 0.7152, 0.0722);
    float luma = dot(color, lw);
    return luma + str * (color - luma);
}
#else
vec3 luminance(vec3 color, float str) {
	return color;
}
#endif

#ifdef DOF
#include "/lib/DOF.glsl"
#endif

#include "/lib/toneMap.glsl"

// Tonemap only, saturation is done before this now
vec3 applyToneMap(vec3 color) {
	#if ToneMap == 0 //Default MC Tonemap//
		color *= exposure;
		//The following fixes colors being crushed due to not adgusting out of the srgb pipeline
		float shoulder = 0.5;
		vec3 over = max(color - shoulder, 0.0);
		float range = 1.0 - shoulder;
		color = min(color, shoulder) + range * (1.0 - exp(-over / range));

	#elif ToneMap == 2 || ToneMap == 1 //ACES & ACES Chroma-Preserving//
		// Exposure adjustment (the way lighting is done leaves the scene overexposed, adjusting this looks better than adjusting the lighting itself)
		vec3 acesIn = color * exposure;
		#if ToneMap == 1
			color = ACESChroma(acesIn, acesChromaStrength);
		#else
			color = ACES(acesIn);
		#endif
		#ifdef highlightRolloff
			color = acesHighlightRolloff(color);
		#endif

	#elif ToneMap == 3 //Filmic_Hejl2015//
		//color = vec3(1.0) - exp(-color * 1.4);
 		//color = pow(color, vec3(1.1));
		color = ToneMapFilmic_Hejl2015(color * exposure, 10.0); //(color.rgb input, float whitepoint)

	#elif ToneMap == 4 //Oceano (wip)//
 		color = pow(color, vec3(1/1.0));
		color = ACES(color * exposure);

	#elif ToneMap == 5 //AgX//
		//color *= 2;  // Exposure adjustment
		color = agxCdl(color * exposure, vec3(1.0), vec3(0.0), vec3(1.75), 1.2);
		color = vec3(1.0) - exp(-color * 3.0);
		//color = luminance(color, saturation);
	#endif
	return color;
}

void main() {

	
	vec3 color = texture2D(colortex0, texcoord).rgb;
	vec4 screenPos = vec4(texcoord, Depth, 1.0);
	vec4 viewPos = gbufferProjectionInverse * (screenPos * 2.0 - 1.0);
		 viewPos /= viewPos.w;

	#ifdef DOF
		 color = getDOF(color);
	#endif

	#ifdef autoExposure
		color *= exp2(texelFetch(amSampler, ivec2(24, 0), 0).r);
	#endif

	// Saturation before the tonemap, doing it after was clipping bright colours (AgX has its own)
	#if ToneMap != 5
		color = max(luminance(color, saturation), 0.0);
	#endif

	color = applyToneMap(color);

	// //Duiker//
	// if (ToneMap == 4) {
	//     color = vec3(1.0) - exp(-color * 0.07);
 	// 	color = pow(color, vec3(1.0));
	// 	color = Duiker(color);
	// 	color = luminance(color, saturation);
	// }

    #ifdef purkinjeShift
        // Adaptation from the whole frame (smallest mip), per pixel was shifting dark daytime shade too
        vec3  avgScene      = textureLod(colortex0, vec2(0.5), 16.0).rgb;
        float adaptationLum = dot(applyToneMap(avgScene), vec3(0.2126, 0.7152, 0.0722)) * 0.5 + 0.01;
        
        color = applyPurkinjeShift(color, adaptationLum);
    #endif

	#ifdef vibrantLook
	// Vibrant Look grade, vibrance, split toning, gentle S-curve
	{
		const vec3 lw = vec3(0.2126, 0.7152, 0.0722);
		vec3  c   = max(color, 0.0);
		float L   = dot(c, lw);
		float mx  = max(c.r, max(c.g, c.b)), mn = min(c.r, min(c.g, c.b));
		float sat = mx > 1e-4 ? (mx - mn) / mx : 0.0;
		c = max(mix(vec3(L), c, 1.0 + 0.30 * (1.0 - sat)), 0.0);
		float hw   = smoothstep(0.15, 0.80, L);
		vec3  tint = mix(vec3(0.95, 1.0, 1.08), vec3(1.05, 1.0, 0.93), hw);
		tint /= dot(tint, lw);
		c *= mix(vec3(1.0), tint, 0.55);
		vec3 s = c * c * (3.0 - 2.0 * c);
		c = mix(c, s, 0.18 * step(c, vec3(1.0)));
		color = c;
	}
	#endif

	//Colour Temperature
	#ifdef colorTemp
    	color *= colorTemperatureToRGB(colorTemperature);
	#endif

	#ifdef FilmGrain
		vec3 noise = (texture2D(noisetex,texcoord*vec2(aspectRatio,1.0)+4.0*frameTimeCounter).rgb*2.0-1.0)*0.013*filmGrain*(1+blindness*5)*(1+darknessFactor*5+darknessLightFactor);
			 color += noise;
	#endif
	
	// TPDF dither
	{
		vec2 dseed = gl_FragCoord.xy + frameTimeCounter * 17.0;
		float r1 = fract(sin(dot(dseed, vec2(12.9898, 78.233))) * 43758.5453);
		float r2 = fract(sin(dot(dseed + 1.7, vec2(12.9898, 78.233))) * 43758.5453);
		color.rgb += (r1 + r2 - 1.0) / 255.0;
	}

/* DRAWBUFFERS:0 */
	gl_FragData[0] = vec4(color, 1.0); //gcolor
}
