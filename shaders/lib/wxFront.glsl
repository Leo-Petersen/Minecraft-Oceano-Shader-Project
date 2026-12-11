// Weather Front //
// where the rain band is, shared by the clouds and the weather overhead (prepare5.csh)
// s = distance along the front's axis from the player, downwind +
// fr = lead edge, trail edge, strength, axis angle (texel 10)
// old = older band still leaving (texel 11)
#ifndef WX_FRONT_INCLUDED
#define WX_FRONT_INCLUDED

// bends in the front line, drift with the clouds
float wxFrontBend(vec2 cloudXZ, vec2 axis) {
	float u = dot(cloudXZ, vec2(-axis.y, axis.x));
	return 1400.0 * sin(u / 8300.0 + 1.7) + 700.0 * sin(u / 3100.0 + 4.2);
}

// rain cloud, behind the lead edge and ahead of the clearing line
float wxFrontRain(float s, vec4 fr, vec3 old) {
	float trail = smoothstep(fr.y - 3000.0, fr.y + 3000.0, s);
	float w = fr.z * (1.0 - smoothstep(fr.x - 2500.0, fr.x + 2500.0, s)) * trail;
	if (old.z > 0.0)
		w = max(w, old.z * (1.0 - smoothstep(old.x - 2500.0, old.x + 2500.0, s))
		                 * smoothstep(old.y - 3000.0, old.y + 3000.0, s));
	return clamp(w, 0.0, 1.0);
}

// more fair cloud, building ahead of the front and lingering behind it
float wxFrontBuild(float s, vec4 fr) {
	bool  hasTrail = fr.y > -5.0e5;
	float trail = hasTrail ? smoothstep(fr.y - 3000.0, fr.y + 3000.0, s) : 1.0;
	float ahead = 0.5 * (1.0 - smoothstep(fr.x, fr.x + 24000.0, s)) * trail;
	float after = hasTrail ? 0.35 * smoothstep(fr.y - 14000.0, fr.y - 2000.0, s) * (1.0 - trail) : 0.0;
	return fr.z * (ahead + after);
}

// tall cloud wall at the leading edge
float wxFrontWall(float s, vec4 fr) {
	float trail = smoothstep(fr.y - 3000.0, fr.y + 3000.0, s);
	float d = (s - fr.x) / 2200.0;
	return fr.z * trail * exp(-d * d);
}
#endif
