// Weather Overhead //
// rain cloud overhead, 0 fair, 1 full rain, from the weather front in prepare5.csh
// particles, puddles and wet surfaces keep rainStrength
#ifndef WX_RAIN_INCLUDED
#define WX_RAIN_INCLUDED
#if defined NETHER || defined END
    #define wxRain 0.0
#else
    #ifndef AM_SAMPLER_DECLARED
    #define AM_SAMPLER_DECLARED
    uniform sampler2D amSampler;   // am_img
    #endif
    // read once, it's used inside the fog and cloud loops
    float wxRainCache = -1.0;
    float wxRainGet() {
        if (wxRainCache < 0.0) wxRainCache = clamp(texelFetch(amSampler, ivec2(23, 0), 0).r, 0.0, 1.0);
        return wxRainCache;
    }
    #define wxRain wxRainGet()
#endif
#endif
