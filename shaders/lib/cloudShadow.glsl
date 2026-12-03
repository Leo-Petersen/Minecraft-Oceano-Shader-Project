// Cloud shadows //
// reads the same coverage map the clouds are marched through, so the shadows match the clouds

#if defined cloudShadows && defined VolumetricClouds && defined OVERWORLD
#define realCloudShadows

#include "/lib/cloudCoverage.glsl"

#ifndef cloudCovSamplerDeclared
#define cloudCovSamplerDeclared
uniform sampler2D cloudCovSampler;
#endif

// how quickly the shadow goes dark inside a cloud, lower = softer edges
#define cloudShadowSoft 0.08

float vcCloudShadow(vec3 pos, vec3 lightDir, int samples) {
    // low sun, the clouds it passes through are far away and the light is weak anyway
    float strength = cloudShadowStrength * smoothstep(0.03, 0.12, lightDir.y) * (1.0 - rainStrength);
    if (strength <= 0.0) return 1.0;

    // where the sun ray enters and leaves the layer, including the headroom for tall clouds
    float layerTop = vcBase + (vcTopCu - vcBase) * (1.0 + cloudHeightVar);
    float t0 = max((vcBase - pos.y) / lightDir.y, 0.0);
    float t1 = (layerTop - pos.y) / lightDir.y;
    if (t1 <= t0) return 1.0;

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
        float env = vcEnvelope(cm.r, relH);
        od += max(env - cloudDetail * (0.2 + relH) * 0.2, 0.0);
    }

    float trans = exp(-od * stepT * cloudDensity * cloudShadowSoft);
    return mix(1.0, trans, strength);
}

// How cloudy it is around the camera, 0 = clear. 5 fetches spread over a few km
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
