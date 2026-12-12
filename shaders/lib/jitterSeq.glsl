// TAA jitter sequence, shared by the gbuffers, deferred and the TAA pass so they always agree
// units: 1.0 = half a rendered pixel, the offset added in clip space is taaJitterOffset() * w / renderSize
#ifndef JITTER_SEQ_INCLUDED
#define JITTER_SEQ_INCLUDED

#ifdef RENDER_SCALED
// Halton(2, 3), any prefix is well spread so TAA_PHASES can be anything up to 32
const vec2 taaJitterTable[32] = vec2[32](
    vec2( 0.000000, -0.333333), vec2(-0.500000,  0.333333), vec2( 0.500000, -0.777778), vec2(-0.750000, -0.111111),
    vec2( 0.250000,  0.555556), vec2(-0.250000, -0.555556), vec2( 0.750000,  0.111111), vec2(-0.875000,  0.777778),
    vec2( 0.125000, -0.925926), vec2(-0.375000, -0.259259), vec2( 0.625000,  0.407407), vec2(-0.625000, -0.703704),
    vec2( 0.375000, -0.037037), vec2(-0.125000,  0.629630), vec2( 0.875000, -0.481481), vec2(-0.937500,  0.185185),
    vec2( 0.062500,  0.851852), vec2(-0.437500, -0.851852), vec2( 0.562500, -0.185185), vec2(-0.687500,  0.481481),
    vec2( 0.312500, -0.629630), vec2(-0.187500,  0.037037), vec2( 0.812500,  0.703704), vec2(-0.812500, -0.407407),
    vec2( 0.187500,  0.259259), vec2(-0.312500,  0.925926), vec2( 0.687500, -0.975309), vec2(-0.562500, -0.308642),
    vec2( 0.437500,  0.358025), vec2(-0.062500, -0.753086), vec2( 0.937500, -0.086420), vec2(-0.968750,  0.580247));

vec2 taaJitterOffset(int frame) {
    return taaJitterTable[frame % TAA_PHASES];
}
#else
//Jitter offset from Chocapic13
const vec2 taaJitterTable[8] = vec2[8](vec2( 0.5, -0.333333),
                                      vec2(-0.25, 0.333333),
                                      vec2( 0.75, 0.111111),
                                      vec2( 0.125, -0.777778),
                                      vec2(-0.375, 0.555556),
                                      vec2( 0.625, -0.111111),
                                      vec2(-0.125, 0.777778),
                                      vec2( 0.875, -0.555556));

vec2 taaJitterOffset(int frame) {
    return taaJitterTable[frame & 7];
}
#endif

#endif
