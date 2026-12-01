// Cloud coverage map //
// bakes coverage and height development around the camera once per frame, so the march only needs
// one fetch per sample and the light march can see the real clouds. 
// r = coverage, g = height development

uniform sampler2D noisetex;
uniform float rainStrength;
uniform float frameTimeCounter;
uniform vec3 cameraPosition;
uniform int worldTime;
float ticks;

layout(local_size_x = 16, local_size_y = 16) in;
const ivec3 workGroups = ivec3(80, 80, 1);          // 1280 / 16, must match cloudMapRes!

layout(rg16f) uniform writeonly image2D cloudCovImg;

#include "/lib/settings.glsl"
#include "/lib/cloudCoverage.glsl"

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	if (px.x >= int(cloudMapRes) || px.y >= int(cloudMapRes)) return;

	ticks = float(worldTime);
	vcWxInit();

	vec2 xz = vcMapOrigin() + (vec2(px) + 0.5) * cloudMapTexel;
	vec2 s  = xz + vcWind;                 // same as vcScrollXZ()
	float cov = vcCoverage(s);
	// always store development, even with no coverage, so filtering at cloud edges stays correct
	float dev = vcDevelopment(s, cov);

	imageStore(cloudCovImg, px, vec4(cov, dev, 0.0, 0.0));
}
