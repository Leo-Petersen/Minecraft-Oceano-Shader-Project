//Thanks to CaptTatsu on helping me implement TAA back when my frontal lobe was underdeveloped

uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;

uniform mat4 gbufferPreviousProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferPreviousModelView;
uniform mat4 gbufferModelViewInverse;

uniform sampler2D colortex7;
uniform sampler2D depthtex1;

//Previous frame reprojection from Chocapic13
vec2 reprojection(vec3 pos){
		vec4 fragpositionPrev = gbufferProjectionInverse * vec4(pos*2.0-1.0,1.);
		fragpositionPrev /= fragpositionPrev.w;
		
		fragpositionPrev = gbufferModelViewInverse * fragpositionPrev;

		vec4 previousPosition = fragpositionPrev + vec4(cameraPosition-previousCameraPosition,0.0)*float(pos.z > 0.56);
		previousPosition = gbufferPreviousModelView * previousPosition;
		previousPosition = gbufferPreviousProjection * previousPosition;
		return previousPosition.xy/previousPosition.w*0.5+0.5;
}

#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex1;
uniform mat4 dhProjectionInverse;
uniform mat4 dhPreviousProjection;

// same as reprojection() but with the DH projection, depthtex1 is 1.0 on DH terrain so it used to
// reproject at the vanilla far plane, which blurred DH and made it lag behind when moving
vec2 reprojectionDH(vec3 pos){
		vec4 fragpositionPrev = dhProjectionInverse * vec4(pos*2.0-1.0,1.);
		fragpositionPrev /= fragpositionPrev.w;

		fragpositionPrev = gbufferModelViewInverse * fragpositionPrev;

		vec4 previousPosition = fragpositionPrev + vec4(cameraPosition-previousCameraPosition,0.0);
		previousPosition = gbufferPreviousModelView * previousPosition;
		previousPosition = dhPreviousProjection * previousPosition;
		return previousPosition.xy/previousPosition.w*0.5+0.5;
}
#endif

// YCoCg with bright colours compressed, so single bright pixels don't take over (fireflies)
vec3 taaToYCoCg(vec3 c) {
    c /= 1.0 + dot(c, vec3(0.2126, 0.7152, 0.0722));
    return vec3( 0.25 * c.r + 0.5 * c.g + 0.25 * c.b,
                 0.5  * c.r              - 0.5  * c.b,
                -0.25 * c.r + 0.5 * c.g - 0.25 * c.b);
}
vec3 taaFromYCoCg(vec3 y) {
    vec3 c = max(vec3(y.x + y.y - y.z, y.x + y.z, y.x - y.y - y.z), 0.0);
    return c / max(1.0 - dot(c, vec3(0.2126, 0.7152, 0.0722)), 1e-4);
}

// Catmull-Rom history in 5 taps, bilinear was slowly blurring the image
vec3 taaHistory(vec2 uv) {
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

    vec3 h = vec3(0.0);
    h += texture2DLod(colortex7, vec2(tc12.x, tc0.y ), 0).gba * (w12.x * w0.y );
    h += texture2DLod(colortex7, vec2(tc0.x,  tc12.y), 0).gba * (w0.x  * w12.y);
    h += texture2DLod(colortex7, vec2(tc12.x, tc12.y), 0).gba * (w12.x * w12.y);
    h += texture2DLod(colortex7, vec2(tc3.x,  tc12.y), 0).gba * (w3.x  * w12.y);
    h += texture2DLod(colortex7, vec2(tc12.x, tc3.y ), 0).gba * (w12.x * w3.y );
    float wSum = w12.x * w0.y + w0.x * w12.y + w12.x * w12.y + w3.x * w12.y + w12.x * w3.y;
    return max(h / wSum, 0.0); // Catmull-Rom can go below zero
}

// moves the history toward the box centre until it's inside, clamping each channel shifted the hue
vec3 taaClipBox(vec3 history, vec3 boxMin, vec3 boxMax) {
    vec3 center  = 0.5 * (boxMax + boxMin);
    vec3 extents = 0.5 * (boxMax - boxMin) + 1e-6;
    vec3 offset  = history - center;
    vec3 ts      = extents / max(abs(offset), vec3(1e-6));
    float t      = clamp(min(ts.x, min(ts.y, ts.z)), 0.0, 1.0);
    return center + offset * t;
}

#define taaVarianceGamma 1.25 // clip box size, lower = less ghosting but more flicker
#define taaHistoryStatic 0.92 // history weight when still
#define taaHistoryMoving 0.82 // history weight when moving fast

#ifdef RENDER_SCALED
// TAA Upsampling //
// colortex0 = this frame at render res (bottom left rsSize pixels), colortex7 = full res history
// each rendered pixel is a sample at its centre minus the jitter, the 3x3 around an output pixel are weighted by how
// close they landed (Blackman-Harris as a gaussian, same as UE4 TAAU) and the history fills in between them
uniform int frameCounter;
#include "/lib/jitterSeq.glsl"

#define taauKernel 2.29 // Blackman-Harris fit, distance in output pixels

void main(){
    vec2  view   = vec2(viewWidth, viewHeight);
    vec2  rSize  = rsSize;
    vec2  rScale = rSize / view;   // rendered pixels per output pixel
    ivec2 rMax   = ivec2(rSize) - 1;
    float temp   = texture2DLod(colortex7, texcoord.xy, 0).r;

    // this output pixel in rendered pixels, and where this frame's samples landed
    vec2  p    = texcoord * rSize;
    vec2  J    = 0.5 * taaJitterOffset(frameCounter);   // same offset the gbuffers added, in rendered pixels
    ivec2 base = ivec2(floor(p + J));                    // sample nearest to p

    vec3  sumC = vec3(0.0);
    float sumW = 0.0;
    float wMax = 0.0;
    vec3  m1 = vec3(0.0), m2 = vec3(0.0);
    vec3  nMin = vec3( 1e9), nMax = vec3(-1e9);
    float zCenter = 1.0;   // nearest sample
    float zNear   = 1.0;   // closest surface around, not the hand, for the reprojection
    float dhNear  = 1.0;   // same for DH, only used when there's no vanilla surface around
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            ivec2 q = clamp(base + ivec2(x, y), ivec2(0), rMax);
            vec3  c = taaToYCoCg(texelFetch(colortex0, q, 0).rgb);
            vec2  d = (vec2(q) + 0.5 - J - p) / rScale;   // where this sample really is, in output pixels
            float w = exp(-taauKernel * dot(d, d));
            sumC += c * w;
            sumW += w;
            wMax  = max(wMax, w);
            m1 += c;
            m2 += c * c;
            nMin = min(nMin, c);
            nMax = max(nMax, c);
            float z = texelFetch(depthtex1, q, 0).r;
            if (x == 0 && y == 0) zCenter = z;
            if (z >= 0.56) zNear = min(zNear, z);
            #ifdef DISTANT_HORIZONS
            if (z >= 1.0) dhNear = min(dhNear, texelFetch(dhDepthTex1, q, 0).r);
            #endif
        }
    }
    // the nearest sample is at most ~0.71 rendered pixels away, so sumW stays above ~0.01 even at 50%
    vec3 cur = sumC / sumW;

    // variance box, never bigger than the neighbourhood min/max
    vec3 mu    = m1 / 9.0;
    vec3 sigma = sqrt(max(m2 / 9.0 - mu * mu, 0.0));
    vec3 boxMin = max(mu - taaVarianceGamma * sigma, nMin);
    vec3 boxMax = min(mu + taaVarianceGamma * sigma, nMax);

    // the hand stays put on screen, everything else reprojects at the closest depth so edges don't ghost
    bool  isHand  = zCenter < 0.56;
    vec2  prvcoord = isHand ? texcoord.xy : reprojection(vec3(texcoord.xy, zNear));
    #ifdef DISTANT_HORIZONS
    // vanilla is always closer than DH, so DH only counts when there's no vanilla surface around
    if (!isHand && zNear >= 1.0 && dhNear < 1.0) prvcoord = reprojectionDH(vec3(texcoord.xy, dhNear));
    #endif
    bool  validReproj = prvcoord.x > 0.0 && prvcoord.x < 1.0 && prvcoord.y > 0.0 && prvcoord.y < 1.0;

    vec3 outC = cur;   // no history, just this frame
    if (validReproj) {
        vec3 history = taaClipBox(taaToYCoCg(taaHistory(prvcoord)), boxMin, boxMax);

        vec2  velocity    = (texcoord.xy - prvcoord) * view;
        float blendfactor = isHand ? taaHistoryMoving
                                   : mix(taaHistoryStatic, taaHistoryMoving, clamp(length(velocity) / 16.0, 0.0, 1.0));
        // a sample right on this pixel counts fully, one that landed between pixels less, the history fills in
        float alpha = (1.0 - blendfactor) * wMax;
        outC = mix(history, cur, alpha);
    }
    vec3 color = taaFromYCoCg(outC);

/* DRAWBUFFERS:07 */
    gl_FragData[0] = vec4(color,1.0);
    gl_FragData[1] = vec4(temp,color);
}
#else
void main(){
    vec3 color = texture2DLod(colortex0,texcoord.xy,0).rgb;
    float temp = texture2DLod(colortex7,texcoord.xy,0).r;
    
    float depth = texture2DLod(depthtex1,texcoord.xy,0).r;
    vec2 prvcoord = reprojection(vec3(texcoord.xy, depth));
    #ifdef DISTANT_HORIZONS
    if (depth >= 1.0) {
        float dhDepth = texture2DLod(dhDepthTex1, texcoord.xy, 0).r;
        if (dhDepth < 1.0) prvcoord = reprojectionDH(vec3(texcoord.xy, dhDepth));
    }
    #endif
    
    vec2 view = 1.0/vec2(viewWidth,viewHeight);
    
    // Neighbourhood mean and variance
    vec3 cur = taaToYCoCg(color);
    vec3 m1 = cur;
    vec3 m2 = cur * cur;
    vec3 nMin = cur;
    vec3 nMax = cur;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            if (x == 0 && y == 0) continue;
            vec3 n = taaToYCoCg(texture2DLod(colortex0, texcoord.xy + vec2(x, y) * view, 0).rgb);
            m1 += n;
            m2 += n * n;
            nMin = min(nMin, n);
            nMax = max(nMax, n);
        }
    }
    vec3 mu    = m1 / 9.0;
    vec3 sigma = sqrt(max(m2 / 9.0 - mu * mu, 0.0));
    // variance box, never bigger than the neighbourhood min/max
    vec3 boxMin = max(mu - taaVarianceGamma * sigma, nMin);
    vec3 boxMax = min(mu + taaVarianceGamma * sigma, nMax);
    
    // Check if reprojection is valid
    bool validReproj = prvcoord.x > 0.0 && prvcoord.x < 1.0 && prvcoord.y > 0.0 && prvcoord.y < 1.0;
    
    if(depth > 0.56 && validReproj){
        vec3 history = taaClipBox(taaToYCoCg(taaHistory(prvcoord)), boxMin, boxMax);

        vec2 velocity = (texcoord.xy-prvcoord.xy)/view;
        float blendfactor = mix(taaHistoryStatic, taaHistoryMoving, clamp(length(velocity) / 16.0, 0.0, 1.0));

        color = taaFromYCoCg(mix(cur, history, blendfactor));
    }
    
/* DRAWBUFFERS:07 */
    gl_FragData[0] = vec4(color,1.0);
    gl_FragData[1] = vec4(temp,color);
}
#endif
