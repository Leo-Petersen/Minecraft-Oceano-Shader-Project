// Cloud coverage map //
// bakes coverage and height development around the camera, so the march only needs
// one fetch per sample and the light march can see the real clouds.
// r = coverage, g = height development
// also bakes the cloud shadow map below

uniform sampler2D noisetex;
uniform float rainStrength;
uniform float frameTimeCounter;
uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;
uniform int frameCounter;
uniform vec3 shadowLightPosition;
uniform mat4 gbufferModelViewInverse;
uniform int worldTime;
float ticks;

layout(local_size_x = 16, local_size_y = 16) in;
const ivec3 workGroups = ivec3(80, 80, 1);          // 1280 / 16, must match cloudMapRes!

layout(rg16f) uniform writeonly image2D cloudCovImg;
layout(rgba16f) uniform writeonly image2D cloudShadowImg;

#define CLOUD_SHADOW_MAP_BUILD
#include "/lib/settings.glsl"
#include "/lib/cloudCoverage.glsl"
#include "/lib/cloudShadow.glsl"

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	if (px.x >= int(cloudMapRes) || px.y >= int(cloudMapRes)) return;

	// an eighth of the map each frame, the clouds drift well under a metre in between
	// all of it when the map moves a texel or right after loading
	bool moved = any(notEqual(floor(cameraPosition.xz / cloudMapTexel), floor(previousCameraPosition.xz / cloudMapTexel)));
	#ifdef realCloudShadows
	moved = moved || any(notEqual(floor(cameraPosition.xz / vcShadowMapTexel), floor(previousCameraPosition.xz / vcShadowMapTexel)));
	#endif
	ivec2 grp8 = ivec2(gl_WorkGroupID.xy) & ivec2(3, 1);
	if (!moved && frameCounter > 16 && grp8.x + grp8.y * 4 != (frameCounter & 7)) return;

	ticks = float(worldTime);
	vcWxInit();

	vec2 xz = vcMapOrigin() + (vec2(px) + 0.5) * cloudMapTexel;
	vec2 s  = xz + vcWind;                 // same as vcScrollXZ()
	float cov = vcCoverage(s);
	// always store development, even with no coverage, so filtering at cloud edges stays correct
	float dev = vcDevelopment(s, cov);

	imageStore(cloudCovImg, px, vec4(cov, dev, 0.0, 0.0));

	// Cloud shadow map //
	// the first 768 x 768 threads, r = sunlight through the clouds, g = rain cloud on the way, b = cloud base
	#ifdef realCloudShadows
	if (px.x < int(vcShadowMapRes) && px.y < int(vcShadowMapRes)) {
		vec3 lightDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
		vec2 sxz = vcShadowMapOrigin() + (vec2(px) + 0.5) * vcShadowMapTexel;
		vec2 sh  = vcCloudShadowMarch(vec3(sxz.x, vcBase, sxz.y), lightDir, 6);
		imageStore(cloudShadowImg, px, vec4(sh, vcBase, 1.0));
	}
	#endif
}
