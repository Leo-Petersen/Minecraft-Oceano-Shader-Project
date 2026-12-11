#include "/lib/wxRain.glsl"
// Night sky (stars and nebula) //
#ifndef nightSkyIncluded
#define nightSkyIncluded

float hash31(vec3 p){
    p = fract(p * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}
float hash21(vec2 p){
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}
float vnoise(vec2 p){
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
float fbm(vec2 p){
    float v = 0.0, amp = 0.5;
    for (int i = 0; i < 5; i++){
        v += amp * vnoise(p);
        p *= 2.0;
        amp *= 0.5;
    }
    return v;
}

//// Stars and nebula ////
#if defined NETHER
    #define nebulaColA vec3(0.22, 0.06, 0.04)
    #define nebulaColB vec3(0.24, 0.09, 0.06)
#elif defined END
    #define nebulaColA vec3(0.35, 0.10, 0.55)
    #define nebulaColB vec3(0.05, 0.30, 0.40)
#else
    #define nebulaColA vec3(0.04, 0.10, 0.55)
    #define nebulaColB vec3(0.05, 0.30, 0.40)
#endif

vec3 Stars(vec3 dir){
    vec3 col = vec3(0.0);
    for (int i = 0; i < 3; i++){
        float scale = 70.0 + float(i) * 110.0;
        vec3 sp   = dir * scale;
        vec3 cell = floor(sp);
        float rnd = hash31(cell);
        if (rnd > 0.988){
            vec3 jitter = (vec3(hash31(cell + 1.0), hash31(cell + 2.0), hash31(cell + 3.0)) - 0.5) * 0.3;
            float d    = length(sp - (cell + 0.5 + jitter));
            float star = pow(smoothstep(0.5, 0.0, d), 8.0);
            vec3 tint  = mix(vec3(0.8, 0.85, 1.0), vec3(1.0, 0.75, 1.0), hash31(cell + 5.0));
            col += star * tint * (0.4 + rnd);
        }
    }
    return col;
}

vec3 Nebula(vec3 dir){
    float t = frameTimeCounter * 0.01;
    vec2 q = dir.xz * 2.5;
    vec2 w = vec2(fbm(q + t), fbm(q + vec2(5.2, 1.3) - t));
    float n = fbm(dir.xz * 3.0 + w * 1.5 + t) * fbm(dir.xy * 3.0 - w - t);
    n = pow(clamp(n * 1.8, 0.0, 1.0), 2.0);
    vec3 neb = mix(nebulaColA, nebulaColB, fbm(dir.xz * 1.5 - t));
    float up = clamp(dir.y * 0.5 + 0.5, 0.0, 1.0);
    return neb * n * up * 0.6;
}

#if !defined NETHER && !defined END
// overworld stars + nebula, faded by night, horizon and rain
vec3 overworldNightSky(vec3 dir) {
	float nightSky = time[5] * transitionFade * smoothstep(0.0, 0.05, dir.y) * (1.0 - wxRain);
	if (nightSky <= 0.0) return vec3(0.0);
	return Nebula(dir) * nightSky * 0.4 + Stars(dir) * nightSky * 4.0;
}
#endif

#endif
