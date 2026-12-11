#include "/lib/wxRain.glsl"
// Cloud shadows //
// same coverage map as the clouds

#if defined cloudShadows && defined VolumetricClouds && defined OVERWORLD
#define realCloudShadows

#include "/lib/cloudCoverage.glsl"

#ifndef cloudCovSamplerDeclared
#define cloudCovSamplerDeclared
uniform sampler2D cloudCovSampler;
#endif

// how quickly the shadow goes dark inside a cloud, lower = softer edges
#define cloudShadowSoft 0.08

float vcBandSunMix = 1.0;   // 0 = leave out the band's shade, fog sky rays

// shadow map grid, centred on the camera, built in prepare4.csh
#define vcShadowMapRes   768.0
#define vcShadowMapTexel 32.0
vec2 vcShadowMapOrigin() {
    return (floor(cameraPosition.xz / vcShadowMapTexel) - vcShadowMapRes * 0.5) * vcShadowMapTexel;
}

// march toward the sun through the cloud layer, x = sunlight through, y = rain cloud on the way
vec2 vcCloudShadowMarch(vec3 pos, vec3 lightDir, int samples) {
    // looked up where the sun ray crosses the cloud layer
    float tm = clamp((0.5 * (vcBase + vcTopCu) - pos.y) / max(lightDir.y, 0.05), 0.0, 20000.0);
    float wxLocal = vcWxAt(pos.xz + lightDir.xz * tm);
    if (lightDir.y < 0.03 || wxLocal >= 1.0) return vec2(1.0, wxLocal);

    // where the sun ray enters and leaves the layer
    float layerTop = vcBase + (vcTopCu - vcBase) * (1.0 + cloudHeightVar);
    float t0 = max((vcBase - pos.y) / lightDir.y, 0.0);
    float t1 = (layerTop - pos.y) / lightDir.y;
    if (t1 <= t0) return vec2(1.0, wxLocal);

    float stepT = (t1 - t0) / float(samples);
    vec2  mapOrigin = vcMapOrigin();
    const float mapEdge = 0.5 / cloudMapRes;

    float od = 0.0;   // optical depth
    for (int i = 0; i < samples; i++) {
        vec3 p = pos + lightDir * (t0 + stepT * (float(i) + 0.5));

        vec2 uv = (p.xz - mapOrigin) / (cloudMapRes * cloudMapTexel);
        vec2 cm = textureLod(cloudCovSampler, clamp(uv, mapEdge, 1.0 - mapEdge), 0.0).rg;
        if (cm.r <= 0.0) continue;

        // same curved shell as the clouds, far away the layer is a bit lower
        vec2  fromCam = p.xz - cameraPosition.xz;
        float alt = p.y + dot(fromCam, fromCam) * (0.5 / cloudPlanetRadius);

        float top  = vcBase + (vcTopCu - vcBase) * vcHeightFacFromDev(cm.g);
        float relH = (alt - vcBase) / (top - vcBase);
        if (relH <= 0.0 || relH >= 1.0) continue;

        // envelope minus the average billow carve, so the shadow is about the size of the cloud
        float env = vcEnvelope(cm.r, relH, wxLocal);
        od += max(env - cloudDetail * (0.2 + relH) * 0.2, 0.0);
    }
    return vec2(exp(-od * stepT * cloudDensity * cloudShadowSoft), wxLocal);
}

#ifndef CLOUD_SHADOW_MAP_BUILD
uniform sampler2D cloudShadowSampler;

float vcCloudShadow(vec3 pos, vec3 lightDir, int samples) {
    // low sun, the clouds it passes through are far away and the light is weak anyway
    float sunK = smoothstep(0.03, 0.12, lightDir.y);
    if (sunK <= 0.0 && vcBandSunMix <= 0.0) return 1.0;

    // below the cloud base it's one fetch from the shadow map, outside the map it marches
    // the base comes from the map too, so vcWxInit only runs when it marches
    vec2 sh = vec2(1.0, 0.0);
    bool fromMap = false;
    float base = vcWxReady ? vcBase : texelFetch(cloudShadowSampler, ivec2(0), 0).b;
    if (base > 1.0 && pos.y < base && lightDir.y >= 0.03) {
        vec2 xz = pos.xz + lightDir.xz * ((base - pos.y) / lightDir.y);
        vec2 uv = (xz - vcShadowMapOrigin()) / (vcShadowMapRes * vcShadowMapTexel);
        if (all(greaterThan(uv, vec2(0.002))) && all(lessThan(uv, vec2(0.998)))) {
            vec4 m = textureLod(cloudShadowSampler, uv, 0.0);
            // a = 1 once written, anything else marches
            if (m.a > 0.99 && !any(isnan(m)) && m.x >= 0.0 && m.x <= 1.0) { sh = m.xy; fromMap = true; }
        }
    }
    if (!fromMap) {
        if (!vcWxReady) vcWxInit();
        sh = vcCloudShadowMarch(pos, lightDir, samples);
    }

    // no sun under a rain band, relative to the weather here
    float bandSun = mix(1.0, clamp((1.05 - sh.y) / (1.05 - clamp(wxRain, 0.0, 1.0)), 0.0, 1.0), vcBandSunMix);
    // no single cloud shadows inside the band
    float strength = cloudShadowStrength * sunK * (1.0 - sh.y);
    return mix(1.0, sh.x, strength) * bandSun;
}
#endif

// how cloudy it is around the camera, 0 = clear
float vcCloudiness() {
    float span = 3000.0 / (cloudMapRes * cloudMapTexel);
    float c = textureLod(cloudCovSampler, vec2(0.5), 0.0).r;
    c += textureLod(cloudCovSampler, vec2(0.5 + span, 0.5), 0.0).r;
    c += textureLod(cloudCovSampler, vec2(0.5 - span, 0.5), 0.0).r;
    c += textureLod(cloudCovSampler, vec2(0.5, 0.5 + span), 0.0).r;
    c += textureLod(cloudCovSampler, vec2(0.5, 0.5 - span), 0.0).r;
    return smoothstep(0.02, 0.15, c * 0.2);
}

#endif
