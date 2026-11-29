
// Scotopic luminance (night vision), shifted toward blue
float getLuminanceScotopic(vec3 color) {
    return dot(color, vec3(0.062, 0.608, 0.330));
}

// Apply Purkinje shift
vec3 applyPurkinjeShift(vec3 color, float adaptationLuminance) {
    
    float scotopicThreshold = 0.008;  
    float photopicThreshold = 0.15;  
    
    float scotopicBlend = 1.0 - smoothstep(scotopicThreshold, photopicThreshold, adaptationLuminance);
    
    if (scotopicBlend < 0.001) {
        return color; // Bright enough, no shift needed
    }
    
    // Get luminance value
    float lumScotopic = getLuminanceScotopic(color);
    
    // Desaturation toward scotopic luminance
    vec3 desaturated = vec3(lumScotopic);
    
    // Slight blue tint to represent the shifted sensitivity
    vec3 scotopicTint = vec3(0.7, 0.85, 1.0);
    vec3 scotopicColor = desaturated * scotopicTint;
        // Apply wavelength-dependent dimming
    vec3 wavelengthDim = vec3(0.5, 0.85, 1.1); // R loses most, B gains slightly
    vec3 dimmedColor = color * mix(vec3(1.0), wavelengthDim, scotopicBlend * 0.7);
    
    float desatAmount = scotopicBlend * scotopicBlend; // Squared for more gradual color loss
    vec3 result = mix(dimmedColor, scotopicColor, desatAmount * 0.10);
    
    float brightnessBoost = 1.0 + scotopicBlend * 0.3;
    result *= brightnessBoost;
    
    return result;
}

vec3 ACES(vec3 color) {
  const float a = 2.51;
  const float b = 0.03;
  const float c = 2.43;
  const float d = 0.59;
  const float e = 0.14;
  return clamp((color * (a * color + b)) / (color * (c * color + d) + e), 0.0, 1.0);
}

// Chroma-preserving ACES // 
// Normal per-channel ACES drains saturation from bright colours
// This keeps ACES brightness response but also keeps part of each pixel's real scene chroma
vec3 ACESChroma(vec3 x, float strength) {
    const vec3 lw = vec3(0.2126, 0.7152, 0.0722);
    vec3  c  = ACES(x);
    float L  = dot(x, lw);
    float Lm = dot(c, lw);
    vec3  hp = max(x * (Lm / max(L, 1e-6)), vec3(0.0));
    float m  = max(hp.r, max(hp.g, hp.b));
    if (m > 1.0) hp = Lm + (hp - Lm) * clamp((1.0 - Lm) / max(m - Lm, 1e-6), 0.0, 1.0);
    return mix(c, hp, strength);
}

// Highlight roll-off //
vec3 acesHighlightRolloff(vec3 mapped) {
    float mx  = max(mapped.r, max(mapped.g, mapped.b));
    float mn  = min(mapped.r, min(mapped.g, mapped.b));
    float mid = mapped.r + mapped.g + mapped.b - mx - mn;
    float k   = smoothstep(0.90, 0.99, mx) * smoothstep(0.60, 0.90, mid) * (1.0 - mn / max(mx, 1e-5));
    return mix(mapped, vec3(mx), k);
}

//http://filmicworlds.com/blog/filmic-tonemapping-operators/
//Similiar look to ACES while still preserving highlights
//Abandoned due to destroying clarity in hue/color changes
vec3 Duiker(vec3 color)
{
   color *= 16;  // Hardcoded Exposure Adjustment
   vec3 x = max(vec3(0.0),color-0.004);
   return (x*(6.2*x+.5))/(x*(6.2*x+1.7)+0.06);
}

//// AgX Tonemapping Implementation (see git link for reference) ////
// https://github.com/dmnsgn/glsl-tone-map/blob/main/agx.glsl
// Missing Deadlines (Benjamin Wrensch): https://iolite-engine.com/blog_posts/minimal_agx_implementation
// Filament: https://github.com/google/filament/blob/main/filament/src/ToneMapper.cpp#L263
// https://github.com/EaryChow/AgX_LUT_Gen/blob/main/AgXBaseRec2020.py

// Three.js: https://github.com/mrdoob/three.js/blob/4993e3af579a27cec950401b523b6e796eab93ec/src/renderers/shaders/ShaderChunk/tonemapping_pars_fragment.glsl.js#L79-L89
// Matrices for rec 2020 <> rec 709 color space conversion
// matrix provided in row-major order so it has been transposed
// https://www.itu.int/pub/R-REP-BT.2407-2017
const mat3 linearRec2020ToLinearSrgb = mat3(
  1.6605, -0.1246, -0.0182,
  -0.5876, 1.1329, -0.1006,
  -0.0728, -0.0083, 1.1187
);

const mat3 linearSrgbToLinearRec2020 = mat3(
  0.6274, 0.0691, 0.0164,
  0.3293, 0.9195, 0.0880,
  0.0433, 0.0113, 0.8956
);

// Converted to column major from blender: https://github.com/blender/blender/blob/fc08f7491e7eba994d86b610e5ec757f9c62ac81/release/datafiles/colormanagement/config.ocio#L358
const mat3 AgXInsetMatrix = mat3(
  0.856627153315983, 0.137318972929847, 0.11189821299995,
  0.0951212405381588, 0.761241990602591, 0.0767994186031903,
  0.0482516061458583, 0.101439036467562, 0.811302368396859
);

// Converted to column major and inverted from https://github.com/EaryChow/AgX_LUT_Gen/blob/ab7415eca3cbeb14fd55deb1de6d7b2d699a1bb9/AgXBaseRec2020.py#L25
// https://github.com/google/filament/blob/bac8e58ee7009db4d348875d274daf4dd78a3bd1/filament/src/ToneMapper.cpp#L273-L278
const mat3 AgXOutsetMatrix = mat3(
  1.1271005818144368, -0.1413297634984383, -0.14132976349843826,
  -0.11060664309660323, 1.157823702216272, -0.11060664309660294,
  -0.016493938717834573, -0.016493938717834257, 1.2519364065950405
);

const float AgxMinEv = -12.47393;
const float AgxMaxEv = 4.026069;

// Sample usage
vec3 agxCdl(vec3 color, vec3 slope, vec3 offset, vec3 power, float Saturation) {
  color = linearSrgbToLinearRec2020 * color; // From three.js

  // 1. agx()
  // Input transform (inset)
  color = AgXInsetMatrix * color;

  color = max(color, 1e-10); // From Filament: avoid 0 or negative numbers for log2

  // Log2 space encoding
  color = clamp(log2(color), AgxMinEv, AgxMaxEv);
  color = (color - AgxMinEv) / (AgxMaxEv - AgxMinEv);

  color = clamp(color, 0.0, 1.0); // From Filament

  // Apply sigmoid function approximation
  // Mean error^2: 3.6705141e-06
  vec3 x2 = color * color;
  vec3 x4 = x2 * x2;
  color = + 15.5     * x4 * x2
          - 40.14    * x4 * color
          + 31.96    * x4
          - 6.868    * x2 * color
          + 0.4298   * x2
          + 0.1191   * color
          - 0.00232;

  // 2. agxLook()
  color = pow(color * slope + offset, power);
  const vec3 lw = vec3(0.2126, 0.7152, 0.0722);
  float luma = dot(color, lw);
  color = luma + Saturation * (color - luma);

  // 3. agxEotf()
  // Inverse input transform (outset)
  color = AgXOutsetMatrix * color;

  // sRGB IEC 61966-2-1 2.2 Exponent Reference EOTF Display
  // NOTE: We're linearizing the output here. Comment/adjust when
  // *not* using a sRGB render target
  color = pow(max(vec3(0.0), color), vec3(2.2)); // From filament: max()

  color = linearRec2020ToLinearSrgb * color; // From three.js
  // Gamut mapping. Simple clamp for now.
	color = clamp(color, 0.0, 1.0);

  return color;
}

// Valid from 1000 to 40000 K (and additionally 0 for pure full white) - unused, but cool
// https://www.shadertoy.com/view/4sc3D7
vec3 colorTemperatureToRGB(const in float temperature){
  // Values from: http://blenderartists.org/forum/showthread.php?270332-OSL-Goodness&p=2268693&viewfull=1#post2268693   
  mat3 m = (temperature <= 6500.0) ? mat3(vec3(0.0, -2902.1955373783176, -8257.7997278925690),
	                                      vec3(0.0, 1669.5803561666639, 2575.2827530017594),
	                                      vec3(1.0, 1.3302673723350029, 1.8993753891711275)) : 
	 								                   mat3(vec3(1745.0425298314172, 1216.6168361476490, -8257.7997278925690),
   	                                    vec3(-2666.3474220535695, -2173.1012343082230, 2575.2827530017594),
	                                      vec3(0.55995389139931482, 0.70381203140554553, 1.8993753891711275)); 
  return mix(clamp(vec3(m[0] / (vec3(clamp(temperature, 1000.0, 40000.0)) + m[1]) + m[2]), vec3(0.0), vec3(1.0)), vec3(1.0), smoothstep(1000.0, 0.0, temperature));
}

//note: from https://pbs.twimg.com/media/CMuhYotUAAAT4bY.jpg:large
vec3 ToneMapFilmic_Hejl2015(vec3 hdr, float whitePt)
{
    vec4 vh = vec4(hdr,whitePt);
    vec4 va = (1.425 * vh) + 0.05; //eval filmic curve
    vec4 vf = ((vh * va + 0.004) / ((vh * (va + 0.55) + 0.0491))) - 0.0821;
    return vf.rgb / vf.www; //white point correction
}
