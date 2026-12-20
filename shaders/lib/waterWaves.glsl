// Water Wave Normal //

#ifndef WATER_WAVES_INCLUDED
#define WATER_WAVES_INCLUDED

bool waterWaveDeferred(vec3 colortex5Rgb) {
	return dot(colortex5Rgb, vec3(1.0)) < 0.003;
}

void waterWaveNormal(vec3 wposAbs, float dist, vec3 worldDir, float faceUp, vec2 pixel,
                     out vec3 waveN, out float waveHeight01, out float waveGlow) {
	waveViewDist = dist;
	waveHeight01 = 0.5;
	waveGlow     = 0.5;
	vec2 sampleXZ = wposAbs.xz;

	#ifdef ParallaxWater
	// Parallax occlusion!
	// The water quad is the top of the wave and the ray is marched down until it goes under the surface, 
	// so crests hide the troughs behind them
	float pomFade = 1.0 - smoothstep(64.0, 112.0, dist);
	if (faceUp > 0.0 && worldDir.y < -0.001 && pomFade > 0.001) {
		float k     = float(WaterDepth) * pomFade;
		float hMax  = 2.5 * wavePomSigma * k;
		float range = 2.0 * hMax;
		float dy    = min(worldDir.y, -0.12);
		vec2  dirH  = worldDir.xz / -dy;	// sideways travel per block of depth
		// larger steps skip crests
		float travel = range * length(dirH);
		int   steps = int(clamp(travel / 0.3, 6.0, float(WaterPoints)));
		// start offset changes every frame
		float jitter = fract(52.9829189 * fract(dot(pixel + 5.588238 * float(frameCounter % 64), vec2(0.06711056, 0.00583715))));

		float pomMedFade = waveFades(waveViewDist).y;
		float prevRay  = 0.0;
		float prevSurf = clamp(wavePomHeight(wposAbs.xz, pomMedFade) * k, -hMax, hMax) - hMax;
		vec2  prevXZ   = wposAbs.xz;
		vec2  hitXZ    = wposAbs.xz + dirH * range;
		for (int i = 1; i <= 64; i++) {
			if (i > steps) break;
			float fr   = (float(i) - 1.0 + jitter) / float(steps);
			float rayY = -range * fr;
			vec2  cXZ  = wposAbs.xz + dirH * (range * fr);
			float surfY = clamp(wavePomHeight(cXZ, pomMedFade) * k, -hMax, hMax) - hMax;
			if (rayY <= surfY) {
				// secant between the last two samples
				float a = prevRay - prevSurf;
				float b = rayY - surfY;
				hitXZ = mix(prevXZ, cXZ, clamp(a / max(a - b, 1e-6), 0.0, 1.0));
				break;
			}
			prevRay = rayY; prevSurf = surfY; prevXZ = cXZ;
		}
		sampleXZ = hitXZ;
	}
	#endif

	vec4 surf  = waveSurface(sampleXZ);
	vec2 slope = surf.xy;

	#ifdef RainRipples
	if (rainStrength > 0.01 && dist < 70.0) {
		float ripFade = 1.0 - smoothstep(24.0, 70.0, dist);
		slope += rainRippleSlope(sampleXZ, frameTimeCounter, rainStrength * ripFade);
	}
	#endif

	waveN = waveNormalFromSlope(slope * waveSteepAt(dist));
	if (faceUp < 0.0) waveN = -waveN;

	// for the depth shading and crest glow (in composite3)
	if (faceUp > 0.0) {
		waveHeight01 = waveHeightTo01(surf.z);
		// crest glow facing
		#ifdef waveSmoothing
		waveGlow = waveGlowLean(surf, worldDir);
		#else
		waveGlow = waveGlowLeanCheap(sampleXZ, worldDir);
		#endif
	}
}

#endif
