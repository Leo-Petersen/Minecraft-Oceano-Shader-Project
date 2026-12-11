// Sky Overcast //
// the sky greys where the rain cloud is, per view direction, sets atmSkyWx
#ifndef WX_SKY_INCLUDED
#define WX_SKY_INCLUDED
#include "/lib/wxRain.glsl"
#include "/lib/wxFront.glsl"
#if !defined NETHER && !defined END
float wxSkyDir(vec3 rd, vec3 camPos) {
	vec4 f10 = texelFetch(amSampler, ivec2(10, 0), 0);
	vec4 f11 = texelFetch(amSampler, ivec2(11, 0), 0);
	vec4 w9  = texelFetch(amSampler, ivec2(9, 0), 0);
	if (f11.a < 0.5 || any(isnan(f10)) || any(isnan(f11))) return clamp(wxRain, 0.0, 1.0);
	if (f10.z <= 0.001 && f11.z <= 0.001) return 0.0;
	// where this view meets the cloud base, no further than ~6 km
	float t  = clamp((300.0 + float(cloudAltitude) + 200.0 - camPos.y) / max(rd.y, 0.025), 0.0, 6000.0);
	vec2  xz = camPos.xz + rd.xz * t;
	vec2  ax = vec2(cos(f10.w), sin(f10.w));
	float s  = dot(xz - camPos.xz, ax) + wxFrontBend(xz + w9.xy, ax);
	return wxFrontRain(s, f10, f11.z > 0.0 ? f11.xyz : vec3(0.0, -1.0e6, 0.0));
}
#else
float wxSkyDir(vec3 rd, vec3 camPos) { return 0.0; }
#endif
#endif
