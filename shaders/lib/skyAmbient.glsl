// Sky Ambient //
// light a surface facing n gets from the sky, SH from prepare6.csh, needs amSampler
#ifndef SKY_AMBIENT_INCLUDED
#define SKY_AMBIENT_INCLUDED
float amSkyUpLum = 0.0;   // set by amSkyIrr
vec3 amSkyIrr(vec3 n) {
    // first four terms only
    vec4 c0 = texelFetch(amSampler, ivec2(12, 0), 0);
    amSkyUpLum = c0.a;
    return max(c0.rgb * 0.282095
             + texelFetch(amSampler, ivec2(13, 0), 0).rgb * (0.488603 * n.y)
             + texelFetch(amSampler, ivec2(14, 0), 0).rgb * (0.488603 * n.z)
             + texelFetch(amSampler, ivec2(15, 0), 0).rgb * (0.488603 * n.x), vec3(0.0));
}

vec3 skyAmbientColor(vec3 worldNormal, vec3 packAmbient) {
    vec3  e   = amSkyIrr(worldNormal);
    const vec3 lw = vec3(0.2126, 0.7152, 0.0722);
    float lUp = amSkyUpLum;   // surface facing up
    if (lUp < 1e-6) return packAmbient;
    // colour from the sky, brightness only follows the direction a little
    float lN  = dot(e, lw);
    float lvl = mix(lUp, lN, skyAmbientDirectional);
    vec3 sky = (lN > 1e-7 ? e / lN : vec3(1.0)) * lvl * (dot(packAmbient, lw) / lUp);
    // blend, 0..1
    return mix(packAmbient, sky, clamp(skyAmbientAmount, 0.0, 1.0));
}
#endif
