// Atmosphere State, once per frame //
// biome under the player eased over a few seconds, and the per-frame medium state amSetup() reads back
// am_img texels: 0-5 medium state, 6 rainable / snow biome, 7 biome easing, 8 weather, 9 wind
// 10, 11, 22 weather front, 23 weather overhead
layout(local_size_x = 1, local_size_y = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);

#include "/lib/settings.glsl"
#include "/lib/wxFront.glsl"

uniform sampler2D noisetex;
uniform sampler2D colortex14;   // transmittance + multiple scattering LUTs
uniform sampler2D colortex15;   // sky-view LUT

uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;
uniform vec3 shadowLightPosition;
uniform vec3 sunPosition;

uniform float viewWidth;
uniform float viewHeight;
uniform float rainStrength;
uniform float wetness;
uniform float frameTime;
uniform float frameTimeCounter;

uniform float temperature;   // biome temperature, about -0.7 (peaks) to 2.0 (desert)
uniform float rainfall;   // biome downfall, 0 (desert) to 1
uniform int   biome_precipitation;   // 0 none, 1 rain, 2 snow

layout(rgba32f) uniform image2D am_img;


#define AM_PREPARE
#include "/lib/time.glsl"
#include "/lib/atmosphereLUT.glsl"
#include "/lib/atmMedium.glsl"
uniform int worldDay;

float wxHash1(float n) { return fract(sin(n * 12.9898 + 4.1414) * 43758.5453); }

void main() {
    // Biome //
    float t = temperature, r = rainfall;
    // both exactly 0 means the uniforms are missing, stay neutral
    bool known = !(t == 0.0 && r == 0.0);

    vec3 target = vec3(0.0);
    if (known) {
        float humid = clamp((r - 0.3) / 0.6, 0.0, 1.0) * clamp(t * 1.25, 0.0, 1.0);   // jungle, swamp, forest
        float dry   = clamp(t - 1.0, 0.0, 1.0) * clamp(1.0 - r * 2.0, 0.0, 1.0);   // desert, badlands, savanna
        float cold  = clamp(1.0 - t * 3.3, 0.0, 1.0);   // snowy, peaks
        target = vec3(humid, dry, cold);
    }

    vec4 prev = imageLoad(am_img, ivec2(7, 0));
    // first frame, start at the target
    if (prev.a < 0.5 || any(isnan(prev)) || any(isinf(prev))) prev = vec4(target, 1.0);
    float k = 1.0 - exp(-max(frameTime, 0.0) / 6.0);   // ~6 s to settle
    vec3 biome = mix(prev.rgb, target, k);
    imageStore(am_img, ivec2(7, 0), vec4(biome, 1.0));

    // can it rain here, eased so puddles don't pop at a border
    float rainHere = known ? (biome_precipitation == 1 ? 1.0 : 0.0) : 1.0;
    float snowHere = known ? (biome_precipitation == 2 ? 1.0 : 0.0) : 0.0;
    vec4 prevR = imageLoad(am_img, ivec2(6, 0));
    if (prevR.a < 0.5 || any(isnan(prevR))) prevR = vec4(rainHere, snowHere, 0.0, 1.0);
    vec2 rs = mix(prevR.rg, vec2(rainHere, snowHere), k);
    imageStore(am_img, ivec2(6, 0), vec4(rs, 0.0, 1.0));

    // Gusts //
    // wind speed rises with the weather and pulses, the offset is accumulated so clouds never jump
    float tg   = frameTimeCounter;
    float wxR  = clamp(wxRain, 0.0, 1.0);
    float puls = (0.5 + 0.5 * sin(tg * 0.21)) * (0.5 + 0.5 * sin(tg * 0.077 + 1.3)) * (0.5 + 0.5 * sin(tg * 0.53 + 4.1));
    float gust = (1.0 + 0.6 * wxR + 0.8 * atmStorm) * (1.0 + fogGusts * puls * (0.25 + 1.1 * wxR + 0.8 * atmStorm));
    vec4 prevW = imageLoad(am_img, ivec2(8, 0));
    float off  = prevW.b;
    if (prevW.a < 0.5 || any(isnan(prevW)) || any(isinf(prevW))) off = frameTimeCounter * cloudWindSpeed;
    off += cloudWindSpeed * gust * clamp(frameTime, 0.0, 0.1);
    amSnow = rs.g * wxR;   // snow falling here
    imageStore(am_img, ivec2(8, 0), vec4(amSnow, gust, off, 1.0));

    // Wind Direction //
    // turns through the day, changes day to day, veers when a front passes, interpolated unwrapped
    float dt   = clamp(frameTime, 0.0, 0.1);
    float dayT = float(worldDay) + ticks / 24000.0;
    float d0   = floor(dayT);
    #define wxDayAngle(d) ((d) * 0.85 + (wxHash1(d) - 0.5) * 2.2)
    float ang  = mix(wxDayAngle(d0), wxDayAngle(d0 + 1.0), smoothstep(0.0, 1.0, fract(dayT)));
    #undef wxDayAngle
    ang += 0.30 * sin(dayT * 6.2832 * 3.0 + 1.7) + 0.12 * sin(tg * 0.013);   // hours, minutes
    ang += 0.9 * clamp((rainStrength - wxRain) * 3.0, -1.0, 1.0);   // front passing
    ang  = 0.2915 + windVariation * (ang - 0.2915) ;   // 0 = fixed direction
    vec2 wdir = vec2(cos(ang), sin(ang));
    vec4 prev9 = imageLoad(am_img, ivec2(9, 0));
    vec2 off2  = prev9.xy;
    if (prevW.a < 0.5 || any(isnan(prev9)) || any(isinf(prev9)) || dot(prev9.zw, prev9.zw) < 0.5) off2 = vec2(off, off * 0.3);
    off2 += wdir * (1.044 * cloudWindSpeed * gust * dt);
    imageStore(am_img, ivec2(9, 0), vec4(off2, wdir));

    // Weather Front //
    // rain comes in as a front from upwind and leaves downwind when it stops
    // positions are distances along the front's axis from the player, downwind = +
    // 10 = lead edge, trail edge, strength, axis angle
    // 11 = older band still leaving (lead, trail, strength), valid
    // 22 = lead time, trail time, mode (0 clear, 1 raining, 2 clearing), last rainStrength
    {
        const float startDist = 16000.0;   // new edges start here, upwind
        const float endDist   = 6000.0;   // where it settles past the player
        const float tIn  = 120.0;   // s for the front to settle, overhead after ~1 min
        const float tOut = 120.0;   // s for the clearing line to settle, clear overhead after ~75 s
        const float noTrail = -1.0e6;

        vec4 frontState = imageLoad(am_img, ivec2(10, 0));
        vec4 frontOld = imageLoad(am_img, ivec2(11, 0));
        vec4 frontTimer = imageLoad(am_img, ivec2(22, 0));
        float r  = rainStrength;
        float downAng = ang + 3.14159265;   // clouds drift toward -wdir

        bool ok = frontOld.a > 0.5 && !any(isnan(frontState)) && !any(isinf(frontState)) && !any(isnan(frontOld)) && !any(isnan(frontTimer));
        if (!ok) {
            // first frame, already raining = front long past
            bool raining = r > 0.3;
            frontState = vec4(raining ? 1.0e5 : 0.0, noTrail, raining ? 1.0 : 0.0, downAng);
            frontOld = vec4(0.0, noTrail, 0.0, 1.0);
            frontTimer = vec4(tIn, 0.0, raining ? 1.0 : 0.0, r);
        }
        float lead = frontState.x, trail = frontState.y, strength = frontState.z, frontAng = frontState.w;
        float leadTime = frontTimer.x, trailTime = frontTimer.y, mode = frontTimer.z, rPrev = frontTimer.w;

        // Events
        bool rising  = r > rPrev + 1e-5;
        bool falling = r < rPrev - 1e-5;
        if (mode < 0.5 && r > 0.02) {
            // rain starts, new front upwind
            mode = 1.0; lead = -startDist; trail = noTrail; strength = 0.0; leadTime = 0.0; frontAng = downAng;
        } else if (mode > 1.5 && rising && r > 0.05) {
            // rain comes back while the last band is leaving
            frontOld = vec4(lead, trail, strength, 1.0);
            mode = 1.0; lead = -startDist; trail = noTrail; strength = 0.0; leadTime = 0.0;
        } else if (mode > 0.5 && mode < 1.5 && ((falling && r < 0.6) || r < 0.01)) {
            // rain stops, clearing line comes in behind the band
            mode = 2.0; trail = min(-startDist, lead - 8000.0); trailTime = 0.0;
        }

        // Movement
        float v      = 1.044 * cloudWindSpeed * gust;
        float vFront = clamp(v * 1.5, 8.0, 25.0);   // about cloud speed
        // the player moves through the weather, teleports are ignored
        vec3  dCam   = cameraPosition - previousCameraPosition;
        vec2  axis   = vec2(cos(frontAng), sin(frontAng));
        float playerMove    = dot(dCam, dCam) < 64.0 * 64.0 ? dot(dCam.xz, axis) : 0.0;
        #define wxEase(t, T) (1.0 - (1.0 - clamp((t) / (T), 0.0, 1.0)) * (1.0 - clamp((t) / (T), 0.0, 1.0)))
        if (mode > 0.5) {
            // fast while far away, slow as it comes over
            if (leadTime < tIn) lead += (wxEase(leadTime + dt, tIn) - wxEase(leadTime, tIn)) * (startDist + endDist);
            else          lead += vFront * (mode > 1.5 ? 1.3 : 1.0) * dt;   // band stretches as it leaves
            leadTime += dt;
        }
        if (mode > 1.5) {
            if (trailTime < tOut) trail += (wxEase(trailTime + dt, tOut) - wxEase(trailTime, tOut)) * (startDist + endDist);
            else           trail += vFront * dt;
            trailTime += dt;
        }
        #undef wxEase
        lead -= playerMove; if (trail > noTrail * 0.5) trail -= playerMove;
        // older band keeps leaving
        if (frontOld.z > 0.0) {
            frontOld.x += vFront * dt - playerMove; frontOld.y += vFront * dt - playerMove;
            if (frontOld.y > 36000.0) frontOld.z = 0.0;   // out of sight
        }

        // strength fades in and out
        float fadeK = 1.0 - exp(-dt / 6.0);
        strength = mix(strength, mode > 0.5 ? 1.0 : 0.0, fadeK);
        if (mode > 1.5 && trail > 36000.0) { mode = 0.0; strength = 0.0; lead = 0.0; trail = noTrail; }
        // front turns with the wind over many minutes
        float turn = downAng - frontAng;
        turn -= 6.2831853 * floor(turn / 6.2831853 + 0.5);
        frontAng += turn * (1.0 - exp(-dt / 300.0));
        // keep the numbers small in a long rain
        lead = min(lead, 2.0e5);

        imageStore(am_img, ivec2(10, 0), vec4(lead, trail, strength, frontAng));
        imageStore(am_img, ivec2(11, 0), vec4(frontOld.xyz, 1.0));
        imageStore(am_img, ivec2(22, 0), vec4(min(leadTime, 1.0e4), min(trailTime, 1.0e4), mode, r));

        // weather overhead, everything that follows the weather reads this through wxRain
        vec4  hereState  = imageLoad(am_img, ivec2(23, 0));
        float sHere = wxFrontBend(cameraPosition.xz + off2, vec2(cos(frontAng), sin(frontAng)));
        float here  = wxFrontRain(sHere, vec4(lead, trail, strength, frontAng), frontOld.z > 0.0 ? frontOld.xyz : vec3(0.0, -1.0e6, 0.0));
        float prevH = (ok && hereState.a > 0.5 && !isnan(hereState.r)) ? hereState.r : here;
        here = mix(prevH, here, 1.0 - exp(-dt / 4.0));
        imageStore(am_img, ivec2(23, 0), vec4(clamp(here, 0.0, 1.0), 0.0, 0.0, 1.0));
    }


    // Medium //
    vec3 sunDir   = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    vec3 lightDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    amSetupCompute(colortex14, colortex15, vec2(viewWidth, viewHeight), sunDir, lightDir, clamp(biome, 0.0, 1.0));
    amPack();
}
