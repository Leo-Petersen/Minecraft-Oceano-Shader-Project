float bayer2(vec2 a){
    a = floor(a);
    return fract( dot(a, vec2(.5, a.y * .75)) );
}

#define bayer4(a)   (bayer2(0.5 * (a)) * 0.25 + bayer2(a))
#define bayer8(a)   (bayer4(0.5 * (a)) * 0.25 + bayer2(a))
#define bayer16(a)  (bayer8(0.5 * (a)) * 0.25 + bayer2(a))
#define bayer32(a)  (bayer16(0.5 * (a)) * 0.25 + bayer2(a))
#define bayer64(a)  (bayer32(0.5 * (a)) * 0.25 + bayer2(a))
float dither64 = bayer64(gl_FragCoord.xy);

float expDepth(float dist){
    return (far * (dist - near)) / (dist * (far - near));
}

float getDepthVol(float depth) {
    return (near * far) / (near * depth + (far * (1.0 - depth)));
}

float shadowStep(sampler2DShadow shadow, vec3 sPos) {
    return shadow2D(shadow, sPos).r;
}

vec4 ShadowSpace(float depth0) {
    vec3 ClipSpace = vec3(rsToScreen(texcoord), depth0) * 2.0 - 1.0;   // texcoord is buffer uv
    vec4 ViewW = gbufferProjectionInverse * vec4(ClipSpace, 1.0);
    vec3 View = ViewW.xyz / ViewW.w;
    vec4 World = gbufferModelViewInverse * vec4(View, 1.0);
    vec4 ShadowSpace = shadowProjection * shadowModelView * World;
    return ShadowSpace;
}

float hgPhase(float cosT, float g){
    float g2 = g * g;
    return (1.0 - g2) / (4.0 * 3.14159265 * pow(max(1.0 + g2 - 2.0 * g * cosT, 1e-4), 1.5));
}
