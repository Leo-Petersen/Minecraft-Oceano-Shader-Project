//ShadowMap//
    const int shadowMapResolution = 2048; // [512 768 1024 1256 1536 2048 3072 4096 6144 8192] Resolution of shadows
    const int noiseTextureResolution = 2048;
    const float sunPathRotation = -30.0f; // [-50.0f -40.0f -30.0f -20.0f -10.0f 0.0f 10.0f 20.0f 30.0f 40.0f 50.0f]
    const float ambientOcclusionLevel = 0.0;
    const float shadowDistance = 256;  // [64 96 128 160 192 224 256 320 384 448 512] enabled or disabled? differs between versions of iris, will test later
    const float shadowDistortion = 0.85; // [0.70 0.75 0.80 0.85 0.90 0.95] Distortion of shadow map
    const float shadowDistanceRenderMul = 1.0;


//Lighting//
    #define shadowMap // WIP, broke this at one point, will re-visit
    #define VoxelLighting
    #define skyLightMap
    #define torchLightMap
        #define torchR 255 // [1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97 98 99 100 101 102 103 104 105 106 107 108 109 110 111 112 113 114 115 116 117 118 119 120 121 122 123 124 125 126 127 128 129 130 131 132 133 134 135 136 137 138 139 140 141 142 143 144 145 146 147 148 149 150 151 152 153 154 155 156 157 158 159 160 161 162 163 164 165 166 167 168 169 170 171 172 173 174 175 176 177 178 179 180 181 182 183 184 185 186 187 188 189 190 191 192 193 194 195 196 197 198 199 200 201 202 203 204 205 206 207 208 209 210 211 212 213 214 215 216 217 218 219 220 221 222 223 224 225 226 227 228 229 230 231 232 233 234 235 236 237 238 239 240 241 242 243 244 245 246 247 248 249 250 251 252 253 254 255]
        #define torchG 160 // [1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97 98 99 100 101 102 103 104 105 106 107 108 109 110 111 112 113 114 115 116 117 118 119 120 121 122 123 124 125 126 127 128 129 130 131 132 133 134 135 136 137 138 139 140 141 142 143 144 145 146 147 148 149 150 151 152 153 154 155 156 157 158 159 160 161 162 163 164 165 166 167 168 169 170 171 172 173 174 175 176 177 178 179 180 181 182 183 184 185 186 187 188 189 190 191 192 193 194 195 196 197 198 199 200 201 202 203 204 205 206 207 208 209 210 211 212 213 214 215 216 217 218 219 220 221 222 223 224 225 226 227 228 229 230 231 232 233 234 235 236 237 238 239 240 241 242 243 244 245 246 247 248 249 250 251 252 253 254 255]
        #define torchB 68 // [1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97 98 99 100 101 102 103 104 105 106 107 108 109 110 111 112 113 114 115 116 117 118 119 120 121 122 123 124 125 126 127 128 129 130 131 132 133 134 135 136 137 138 139 140 141 142 143 144 145 146 147 148 149 150 151 152 153 154 155 156 157 158 159 160 161 162 163 164 165 166 167 168 169 170 171 172 173 174 175 176 177 178 179 180 181 182 183 184 185 186 187 188 189 190 191 192 193 194 195 196 197 198 199 200 201 202 203 204 205 206 207 208 209 210 211 212 213 214 215 216 217 218 219 220 221 222 223 224 225 226 227 228 229 230 231 232 233 234 235 236 237 238 239 240 241 242 243 244 245 246 247 248 249 250 251 252 253 254 255]
    #define lightingQuality 2 // [1 2 3 4 5 6 7 8 9 10]
    #define shadowPCSS // Contact hardening shadows, sharp where things touch and softer further away. Filter strength sets the light size
        #define ambientStr 1.00 // [0.01 0.02 0.03 0.04 0.05 0.06 0.07 0.08 0.09 0.10 0.20 0.30 0.40 0.50 0.60 0.70 0.80 0.90 1.00 1.25 1.50 1.75 2.00 2.25 2.50 2.75 3.00 3.25 3.50 3.75 4.00 4.25 4.50 4.75 5.00]
        #define filterStr 0.30 // [0.00 0.01 0.02 0.03 0.04 0.05 0.06 0.07 0.08 0.09 0.10 0.15 0.20 0.25 0.30 0.40 0.50 0.60 0.70 0.80 0.90 1.00 1.25 1.50 1.75 2.00 2.25 2.50 2.75 3.00 3.25 3.50 3.75 4.00 4.25 4.50 4.75 5.00]   
        #define lightStr 1.00 // [0.01 0.02 0.03 0.04 0.05 0.06 0.07 0.08 0.09 0.10 0.20 0.30 0.40 0.50 0.60 0.70 0.80 0.90 1.00 1.25 1.50 1.75 2.00 2.25 2.50 2.75 3.00 3.25 3.50 3.75 4.00 4.25 4.50 4.75 5.00]
        #define min_skyLightMap 0.05 // [0 0.05 0.1 0.15 0.2 0.25 0.3 0.35 0.4 0.45 0.5 0.55 0.6 0.65 0.7 0.75 0.8 0.85 0.9 0.95 1]
        #define sunStrength 30 // [1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97 98 99 100]
        #define distAmbient 0.75 // [0.5 0.55 0.6 0.65 0.7 0.75 0.8 0.85 0.9 0.95 1.0]
    #define skyAmbient // Shade lit by the real sky colour
        #define skyAmbientAmount 1.0 // [0.0 0.25 0.5 0.75 1.0]
        #define skyAmbientDirectional 0.25 // [0.0 0.25 0.5 0.75 1.0] Darker sides and undersides
    #define AO
        #define aoQuality 2   // [2 3 4 5 6 7 8 9 10 11 12] 
        #define aoRadius 1.5 // [0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0 1.1 1.2 1.3 1.4 1.5 1.6 1.7 1.8 1.9 2.0 2.1 2.2 2.3 2.4 2.5 2.6 2.7 2.8 2.9 3.0 3.1 3.2 3.3 3.4 3.5 3.6 3.7 3.8 3.9 4.0]
        #define aoStrength 1.0 // [0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0 1.1 1.2 1.3 1.4 1.5 1.6 1.7 1.8 1.9 2.0 2.1 2.2 2.3 2.4 2.5 2.6 2.7 2.8 2.9 3.0 3.1 3.2 3.3 3.4 3.5 3.6 3.7 3.8 3.9 4.0]
    #define SubsurfaceScattering
        #define sssQuality 8 // [1 2 3 4 5 6 7 8 9 10 11 12]
    //#define PixelLockedShadows // Make shadows pixel-locked to the world grid, like Bedrock shaders
        #define shadowPixelResolution 16 // [16 32 64 128 256 512 1024 2048 4096] grid cells per block. Match to texture pack resolution / preference


//BounceLight//
    #define BounceLight
        #define BounceLightStr 1.25 //[0.01 0.02 0.03 0.04 0.05 0.06 0.07 0.08 0.09 0.10 0.20 0.30 0.40 0.50 0.60 0.70 0.80 0.90 1.00 1.25 1.50 1.75 2.00]
        #define BounceRSM // Bounce colour from nearby sunlit blocks
        #define bounceTemporal // Smooth the bounce over several frames
        #define bounceSamples 4 //[3 4 6 8 12 16] Samples per pixel
        #define bounceRadius 10.0 //[3.0 4.0 6.0 8.0 10.0 12.0] Bounce distance in blocks
        #define bounceRealism 0.6 //[0.0 0.2 0.4 0.6 0.8 1.0] Extra bounce on faces facing sunlit ground
        #define canopyShade 0.6 //[0.0 0.2 0.4 0.6 0.8] Darker under canopies and overhangs


//Water//
    #define Reflections // currently not functional, will revisit
    #define RainRipples
    #define ParallaxWater
        #define WaterDepth 1.00 //[0.50 1.00 1.50 2.00 2.50 3.00 4.00] //Depth of water
        #define WaterPoints 32 //[12 16 24 32 48 64]
        #define waveReflFilter 16
        #define waveDistanceFade
        #define waveCrestExp 0.42 // lower = broader waves, higher = sharper waves, 0.5 is equivalent to what I used before
        #define waveDepthShading 0.15 //[0 0.05 0.1 0.15 0.2 0.25 0.3 0.35 0.4 0.45 0.5 0.55 0.6 0.65 0.7 0.75 0.8 0.85 0.9 0.95 1] Darker troughs, lighter crests
        //#define waveSmoothing // smoother waves without the creases, costs a few fps
        #define waveNormalStrength 2.0 //[0.5 0.75 1.0 1.5 2.0 2.5 3.0 4.0 5.0] How steep the waves look in the lighting, not the height
        #define rippleStrength 0.6 //[0.0 0.2 0.4 0.6 0.8 1.0] How strong the small ripples are on top of the bigger waves
        #define rippleSharpness 0.75 //[0.0 0.25 0.5 0.75 1.0] How crisp the small ripples are
        #define waveStretch 0.5 //[0.0 0.25 0.5 0.75 1.0] Stretches the waves into longer crest lines
        #define waterSunWidth 0.010 //[0.010 0.015 0.025 0.035 0.050 0.065 0.088] Size of the sun reflection
        #define waterSSSStrength 1.00 //[0.00 0.10 0.25 0.50 0.75 1.00 1.25 1.50 2.00 2.50 3.00] Sunlight glowing through the wave crests
        #define crestGlowSide 0.04 //[0.00 0.02 0.04 0.06 0.08 0.10 0.15] Crest glow with the sun beside or behind you
        #define crestGlowSun 0.20 //[0.00 0.10 0.15 0.20 0.25 0.30 0.40 0.50] Crest glow looking toward the sun
        #define crestGlowCoverage 0.5 //[0.0 0.25 0.5 0.75 1.0] How much of each wave face lights up
        #define crestGlowHeight 0.35 //[0.0 0.25 0.35 0.5 0.75 1.0] How far down the waves the glow reaches, low is only the crests
        #define crestGlowMorning 0.5 //[0.0 0.25 0.5 0.75 1.0] Crest glow strength in the morning, back to full by noon
        #define crestGlowFar 0.25 //[0.0 0.25 0.5 0.75 1.0] Keeps some crest glow at a distance
    #define rainReflection
    #define Caustics
        #define causticStrength 1.0 //[0.0 0.25 0.5 0.75 1.0 1.5 2.0] How strong the caustics are
        #define causticScale 1.4 //[1.0 1.2 1.4 1.6 1.8 2.0] How small the caustic patterns are (1.0 matches the size of the waves), (higher is finer)
        #define causticFocusMul 1.0 //[0.5 0.75 1.0 1.25 1.5 2.0] How strongly the waves focus light, higher gives brighter, tighter caustics
        #define shallowwaterR 4  // [1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97 98 99 100 101 102 103 104 105 106 107 108 109 110 111 112 113 114 115 116 117 118 119 120 121 122 123 124 125 126 127 128 129 130 131 132 133 134 135 136 137 138 139 140 141 142 143 144 145 146 147 148 149 150 151 152 153 154 155 156 157 158 159 160 161 162 163 164 165 166 167 168 169 170 171 172 173 174 175 176 177 178 179 180 181 182 183 184 185 186 187 188 189 190 191 192 193 194 195 196 197 198 199 200 201 202 203 204 205 206 207 208 209 210 211 212 213 214 215 216 217 218 219 220 221 222 223 224 225 226 227 228 229 230 231 232 233 234 235 236 237 238 239 240 241 242 243 244 245 246 247 248 249 250 251 252 253 254 255]
        #define shallowwaterG 100  // [1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97 98 99 100 101 102 103 104 105 106 107 108 109 110 111 112 113 114 115 116 117 118 119 120 121 122 123 124 125 126 127 128 129 130 131 132 133 134 135 136 137 138 139 140 141 142 143 144 145 146 147 148 149 150 151 152 153 154 155 156 157 158 159 160 161 162 163 164 165 166 167 168 169 170 171 172 173 174 175 176 177 178 179 180 181 182 183 184 185 186 187 188 189 190 191 192 193 194 195 196 197 198 199 200 201 202 203 204 205 206 207 208 209 210 211 212 213 214 215 216 217 218 219 220 221 222 223 224 225 226 227 228 229 230 231 232 233 234 235 236 237 238 239 240 241 242 243 244 245 246 247 248 249 250 251 252 253 254 255]
        #define shallowwaterB 135 // [1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97 98 99 100 101 102 103 104 105 106 107 108 109 110 111 112 113 114 115 116 117 118 119 120 121 122 123 124 125 126 127 128 129 130 131 132 133 134 135 136 137 138 139 140 141 142 143 144 145 146 147 148 149 150 151 152 153 154 155 156 157 158 159 160 161 162 163 164 165 166 167 168 169 170 171 172 173 174 175 176 177 178 179 180 181 182 183 184 185 186 187 188 189 190 191 192 193 194 195 196 197 198 199 200 201 202 203 204 205 206 207 208 209 210 211 212 213 214 215 216 217 218 219 220 221 222 223 224 225 226 227 228 229 230 231 232 233 234 235 236 237 238 239 240 241 242 243 244 245 246 247 248 249 250 251 252 253 254 255]
        #define deepwaterR 3  // [1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97 98 99 100 101 102 103 104 105 106 107 108 109 110 111 112 113 114 115 116 117 118 119 120 121 122 123 124 125 126 127 128 129 130 131 132 133 134 135 136 137 138 139 140 141 142 143 144 145 146 147 148 149 150 151 152 153 154 155 156 157 158 159 160 161 162 163 164 165 166 167 168 169 170 171 172 173 174 175 176 177 178 179 180 181 182 183 184 185 186 187 188 189 190 191 192 193 194 195 196 197 198 199 200 201 202 203 204 205 206 207 208 209 210 211 212 213 214 215 216 217 218 219 220 221 222 223 224 225 226 227 228 229 230 231 232 233 234 235 236 237 238 239 240 241 242 243 244 245 246 247 248 249 250 251 252 253 254 255]
        #define deepwaterG 36 // [1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97 98 99 100 101 102 103 104 105 106 107 108 109 110 111 112 113 114 115 116 117 118 119 120 121 122 123 124 125 126 127 128 129 130 131 132 133 134 135 136 137 138 139 140 141 142 143 144 145 146 147 148 149 150 151 152 153 154 155 156 157 158 159 160 161 162 163 164 165 166 167 168 169 170 171 172 173 174 175 176 177 178 179 180 181 182 183 184 185 186 187 188 189 190 191 192 193 194 195 196 197 198 199 200 201 202 203 204 205 206 207 208 209 210 211 212 213 214 215 216 217 218 219 220 221 222 223 224 225 226 227 228 229 230 231 232 233 234 235 236 237 238 239 240 241 242 243 244 245 246 247 248 249 250 251 252 253 254 255]
        #define deepwaterB 52 // [1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97 98 99 100 101 102 103 104 105 106 107 108 109 110 111 112 113 114 115 116 117 118 119 120 121 122 123 124 125 126 127 128 129 130 131 132 133 134 135 136 137 138 139 140 141 142 143 144 145 146 147 148 149 150 151 152 153 154 155 156 157 158 159 160 161 162 163 164 165 166 167 168 169 170 171 172 173 174 175 176 177 178 179 180 181 182 183 184 185 186 187 188 189 190 191 192 193 194 195 196 197 198 199 200 201 202 203 204 205 206 207 208 209 210 211 212 213 214 215 216 217 218 219 220 221 222 223 224 225 226 227 228 229 230 231 232 233 234 235 236 237 238 239 240 241 242 243 244 245 246 247 248 249 250 251 252 253 254 255]
        #define crestGlowR 35  // [1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97 98 99 100 101 102 103 104 105 106 107 108 109 110 111 112 113 114 115 116 117 118 119 120 121 122 123 124 125 126 127 128 129 130 131 132 133 134 135 136 137 138 139 140 141 142 143 144 145 146 147 148 149 150 151 152 153 154 155 156 157 158 159 160 161 162 163 164 165 166 167 168 169 170 171 172 173 174 175 176 177 178 179 180 181 182 183 184 185 186 187 188 189 190 191 192 193 194 195 196 197 198 199 200 201 202 203 204 205 206 207 208 209 210 211 212 213 214 215 216 217 218 219 220 221 222 223 224 225 226 227 228 229 230 231 232 233 234 235 236 237 238 239 240 241 242 243 244 245 246 247 248 249 250 251 252 253 254 255]
        #define crestGlowG 205 // [1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97 98 99 100 101 102 103 104 105 106 107 108 109 110 111 112 113 114 115 116 117 118 119 120 121 122 123 124 125 126 127 128 129 130 131 132 133 134 135 136 137 138 139 140 141 142 143 144 145 146 147 148 149 150 151 152 153 154 155 156 157 158 159 160 161 162 163 164 165 166 167 168 169 170 171 172 173 174 175 176 177 178 179 180 181 182 183 184 185 186 187 188 189 190 191 192 193 194 195 196 197 198 199 200 201 202 203 204 205 206 207 208 209 210 211 212 213 214 215 216 217 218 219 220 221 222 223 224 225 226 227 228 229 230 231 232 233 234 235 236 237 238 239 240 241 242 243 244 245 246 247 248 249 250 251 252 253 254 255]
        #define crestGlowB 200 // [1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97 98 99 100 101 102 103 104 105 106 107 108 109 110 111 112 113 114 115 116 117 118 119 120 121 122 123 124 125 126 127 128 129 130 131 132 133 134 135 136 137 138 139 140 141 142 143 144 145 146 147 148 149 150 151 152 153 154 155 156 157 158 159 160 161 162 163 164 165 166 167 168 169 170 171 172 173 174 175 176 177 178 179 180 181 182 183 184 185 186 187 188 189 190 191 192 193 194 195 196 197 198 199 200 201 202 203 204 205 206 207 208 209 210 211 212 213 214 215 216 217 218 219 220 221 222 223 224 225 226 227 228 229 230 231 232 233 234 235 236 237 238 239 240 241 242 243 244 245 246 247 248 249 250 251 252 253 254 255]
        #define AbsorptionCoeffR 0.55 // [0.01 0.02 0.03 0.04 0.05 0.06 0.07 0.08 0.09 0.10 0.11 0.12 0.13 0.14 0.15 0.16 0.17 0.18 0.19 0.20 0.21 0.22 0.23 0.24 0.25 0.26 0.27 0.28 0.29 0.30 0.31 0.32 0.33 0.34 0.35 0.36 0.37 0.38 0.39 0.40 0.41 0.42 0.43 0.44 0.45 0.46 0.47 0.48 0.49 0.50 0.51 0.52 0.53 0.54 0.55 0.56 0.57 0.58 0.59 0.60 0.61 0.62 0.63 0.64 0.65 0.66 0.67 0.68 0.69 0.70 0.71 0.72 0.73 0.74 0.75 0.76 0.77 0.78 0.79 0.80 0.81 0.82 0.83 0.84 0.85 0.86 0.87 0.88 0.89 0.90 0.91 0.92 0.93 0.94 0.95 0.96 0.97 0.98 0.99 1.00]
        #define AbsorptionCoeffG 0.07 // [0.01 0.02 0.03 0.04 0.05 0.06 0.07 0.08 0.09 0.10 0.11 0.12 0.13 0.14 0.15 0.16 0.17 0.18 0.19 0.20 0.21 0.22 0.23 0.24 0.25 0.26 0.27 0.28 0.29 0.30 0.31 0.32 0.33 0.34 0.35 0.36 0.37 0.38 0.39 0.40 0.41 0.42 0.43 0.44 0.45 0.46 0.47 0.48 0.49 0.50 0.51 0.52 0.53 0.54 0.55 0.56 0.57 0.58 0.59 0.60 0.61 0.62 0.63 0.64 0.65 0.66 0.67 0.68 0.69 0.70 0.71 0.72 0.73 0.74 0.75 0.76 0.77 0.78 0.79 0.80 0.81 0.82 0.83 0.84 0.85 0.86 0.87 0.88 0.89 0.90 0.91 0.92 0.93 0.94 0.95 0.96 0.97 0.98 0.99 1.00]
        #define AbsorptionCoeffB 0.02 // [0.01 0.02 0.03 0.04 0.05 0.06 0.07 0.08 0.09 0.10 0.11 0.12 0.13 0.14 0.15 0.16 0.17 0.18 0.19 0.20 0.21 0.22 0.23 0.24 0.25 0.26 0.27 0.28 0.29 0.30 0.31 0.32 0.33 0.34 0.35 0.36 0.37 0.38 0.39 0.40 0.41 0.42 0.43 0.44 0.45 0.46 0.47 0.48 0.49 0.50 0.51 0.52 0.53 0.54 0.55 0.56 0.57 0.58 0.59 0.60 0.61 0.62 0.63 0.64 0.65 0.66 0.67 0.68 0.69 0.70 0.71 0.72 0.73 0.74 0.75 0.76 0.77 0.78 0.79 0.80 0.81 0.82 0.83 0.84 0.85 0.86 0.87 0.88 0.89 0.90 0.91 0.92 0.93 0.94 0.95 0.96 0.97 0.98 0.99 1.00]
        #define waterTurbidity 0.04 // [0.0 0.02 0.04 0.06 0.08 0.10 0.12 0.15 0.20 0.25 0.30 0.40 0.50] Suspended particles in water (per block)
    #define reflectedCaustics
        #define reflectedCausticsStrength 1.0 // [0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0 1.1 1.2 1.3 1.4 1.5 1.6 1.7 1.8 1.9 2.0]
    #define depthFogStr 1.0 // [0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0 1.1 1.2 1.3 1.4 1.5 1.6 1.7 1.8 1.9 2.0]
    #define underFogStr 1.0 // [0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0 1.1 1.2 1.3 1.4 1.5 1.6 1.7 1.8 1.9 2.0]
    

//Parallax&Materials//
    //#define Parallax
        #define parallaxDepth       0.25 // [0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
        #define parallaxQuality     64   // [16 24 32 48 64 96 128 192 256]
        #define parallaxSmoothness  0.10  // [0.0 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
        #define parallaxEdgeChamfer 0.08 // [0.02 0.04 0.06 0.08 0.10 0.15 0.20 0.25]
        #define parallaxNearDist    1 // [1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50]
        #define parallaxFarDist     24 // [1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50]
        #define ParallaxSlopeNormals
        #define ParallaxAO
        //#define ParallaxSeams
        #define ParallaxTranslucents
    #define ParallaxShadow
        #define parallaxShadowQuality  12   // [4 6 8 10 12 16 20 24]
        #define parallaxShadowSoftness 0.1 // [0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0]
    #define materialEmission 
        #define emissionStrength 25 // [1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97 98 99 100]
    #define beamBrightness 3.0 // [1.0 2.0 3.0 4.0 5.0 6.0 7.0 8.0 10.0 12.0 15.0 20.0]
    #define lightningBrightness 4.0 // [4.0 6.0 8.0 10.0 12.0 14.0 16.0 20.0 25.0 30.0 40.0]
    #define lightningDensity 1.2 // [0.6 0.8 1.0 1.2 1.5 2.0 3.0]
    #define lightningFlashFx // Lightning lights up the sky, clouds, terrain, reflections and rain
        #define lightningFlashStrength 0.75 // [0.25 0.5 0.75 1.0 1.25 1.5 2.0 2.5 3.0]
    #define stormIntensity 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5]
    #define rainOpacity 0.15 // [0.05 0.08 0.1 0.12 0.15 0.18 0.2 0.25 0.3 0.4]
    #define snowOpacity 0.6 // [0.2 0.3 0.4 0.5 0.6 0.7 0.8 1.0]


//BRDF//
    #define CookTorranceGGXBRDF
    //#define materialReflections
        #define ssrMaxAlpha 0.5 //[0.25 0.35 0.5 0.65]
        #define reflConeScale 1.0 //[0.5 0.75 1.0 1.5 2.0]
        #define reflGroundAlbedo 0.4 //[0.2 0.3 0.4 0.5 0.6 0.7 0.8]
        #define metalDiffuse 0.20 //[0.0 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
        #define hardcodedMetals // LabPBR measured metals (230 to 237)
            #define hcMetalBrightness 1.00 //[0.80 0.90 1.00 1.05 1.10 1.15 1.20 1.25 1.30 1.40 1.50 1.60 1.80 2.00]
            #define hcTintRef 0.8 //[0.5 0.6 0.7 0.8 0.9 1.0]


//Fog//
    // Air, haze and mist, lib/atmMedium.glsl
    #define atmosphereFog // Aerial perspective
        #define atmosApDensity 0.015 //[0.000 0.005 0.010 0.015 0.020 0.025 0.030 0.035 0.040 0.050 0.060 0.080 0.100 0.150 0.200] air density, 0.015 = 12x real air
        #define fogHazeDensity 1.00 //[0.00 0.25 0.50 0.75 1.00 1.50 2.00 3.00 4.00] aerosols, horizon haze and sun glow
        #define fogHorizonMatch 1.00 //[0.00 0.25 0.50 0.75 1.00] far terrain fades into the sky colour
        #define biomeAtmosphere // Air changes with the biome
            #define biomeAirStrength 1.0 //[0.0 0.25 0.5 0.75 1.0 1.5 2.0]
        #define fogAirSaturation 0.50 //[0.00 0.25 0.50 0.75 1.00] fade colour, 1 = physical, 0 = grey
    #define skyTwilightAdapt 0.5 //[0.0 0.25 0.3 0.35 0.4 0.45 0.5 0.55 0.6 0.7]
    #define skyTwilightMax 6.0 //[2.0 3.0 4.0 5.0 6.0 8.0]
    #define volumetricLight // Light shafts from blocks and clouds
        #define volumetricFogQuality 8 //[1 2 3 4 5 6 7 8 9 10 12 14 16 18 20]
        #define fogTemporal // Smooths the fog over frames
        #define fogLowRes // 1/3 resolution fog instead of 1/2
        #ifdef fogLowRes
            #define volFogScale (1.0 / 3.0)
        #else
            #define volFogScale 0.5
        #endif
        #define FogAltitude 85 //[40 45 50 55 60 63 65 70 75 80 85 90 95 100 110 120 130 140 150 175 200 250 300]
        #define FogStrength 0.25 //[0.0 0.05 0.1 0.15 0.2 0.25 0.3 0.35 0.4 0.45 0.5 0.6 0.7 0.8 0.9 1 1.25 1.5 1.75 2 2.5 3 4 5]
        #define fogMistMorning 1.0 //[0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0] sunrise mist
        #define fogMistRain 1.0 //[0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0] rain mist
        #define fogMistNoise // Patchy drifting mist
        #define fogMistFar 0.7 //[0.0 0.25 0.5 0.7 1.0] distant mist
        #define fogAfterRain 1.0 //[0.0 0.5 1.0 1.5 2.0] mist after rain
        #define rainShafts // Distant rain showers, needs Cloud Shadows
            #define rainShaftDensity 1.0 //[0.25 0.5 0.75 1.0 1.5 2.0 3.0]
            #define fogClearShowers 1.0 //[0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0]
            #define rainShaftBrightness 0.8 //[0.4 0.5 0.6 0.7 0.8 0.9 1.0 1.1 1.25]
            #define windVariation 1.0 //[0.0 0.5 1.0] Wind direction changes
        #define fogGusts 1.0 //[0.0 0.5 1.0 1.5 2.0] gusty wind
        #define fogSnow 1.0 //[0.0 0.5 1.0 1.5 2.0] snowfall fog
        #define fogMoonlight 1.0 //[0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0] moonlit fog
        #define fogShaftContrast 2.0 //[1.0 1.5 2.0 2.5 3.0 4.0] shaft contrast
        #define shaftAnisotropy 0.60   // glow around the sun
        #define shaftStrength 1.6      // underwater shafts
        #define cloudRays              // cloud shadows in the air, needs Cloud Shadows
            #define cloudRayStrength 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0] shadowed air against the sky
            #define cloudRayShadow 1.0   // [0.0 0.2 0.4 0.6 0.8 1.0] cloud shadows in lit air
    #define fogBlur
        //#define rainfogBlur // Needs to be re-ordered in the pipeline, too much effort for what it's worth currently
    #define BorderFog
    #define caveFog
        #define caveFogStrength 1.0 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0 1.1 1.2 1.3 1.4 1.5 1.6 1.7 1.8 1.9 2.0 2.1 2.2 2.3 2.4 2.5 2.6 2.7 2.8 2.9 3.0 3.1 3.2 3.3 3.4 3.5 3.6 3.7 3.8 3.9 4.0]


//Post//
    #define TAA
    #define RENDER_SCALE_PCT 70 // [50 58 67 70 75 80 85 90 100] Internal resolution in percent, TAA upsamples it back to full res
        #define upscaleSharpness 0.60 // [0.00 0.10 0.20 0.30 0.40 0.50 0.60 0.70 0.80 0.90 1.00] Sharpening after the upsample, only below 100%
    #define ToneMap 1 //[0 1 2 3 5]
    #define vibrantLook // Warmer sun, bluer shade, more colour
        #define acesChromaStrength 0.5 //[0.2 0.3 0.4 0.5 0.6 0.7 0.8 1.0] [ACES Chroma-Preserving] how much real colour is given back to bright areas
        #define highlightRolloff // [ACES] sky beside a low sun fades to white instead of clipping
    #define exposure 0.95 //[0 0.05 0.1 0.15 0.2 0.25 0.3 0.35 0.4 0.45 0.5 0.55 0.6 0.65 0.7 0.75 0.8 0.85 0.9 0.95 1 1.05 1.1 1.15 1.2 1.25 1.3 1.35 1.4 1.45 1.5 1.55 1.6 1.65 1.7 1.75 1.8 1.85 1.9 1.95 2]
    #define autoExposure // Eye adaptation
    //#define colorTemp
        #define colorTemperature 5700 //[0 1050 1200 1350 1500 1650 1800 1950 2100 2250 2400 2550 2700 2850 3000 3150 3300 3450 3600 3750 3900 4050 4200 4350 4500 4650 4800 4950 5100 5250 5400 5550 5700 5850 6000 6150 6300 6450 6600 6750 6900 7050 7200 7350 7500 7650 7800 7950 8100 8250 8400 8550 8700 8850 9000 9150 9300 9450 9600 9750 9900 10050 10200 10350 10500 10650 10800 10950 11100 11250 11400 11550 11700 11850 12000 12150 12300 12450 12600 12750 12900 13050 13200 13350 13500 13650 13800 13950 14100 14250 14400 14550 14700 14850 15000 15150 15300 15450 15600 15750 15900 16050 16200 16350 16500 16650 16800 16950 17100 17250 17400 17550 17700 17850 18000 18150 18300 18450 18600 18750 18900 19050 19200 19350 19500 19650 19800 19950 20100 20250 20400 20550 20700 20850 21000 21150 21300 21450 21600 21750 21900 22050 22200 22350 22500 22650 22800 22950 23100 23250 23400 23550 23700 23850 24000 24150 24300 24450 24600 24750 24900 25050 25200 25350 25500 25650 25800 25950 26100 26250 26400 26550 26700 26850 27000 27150 27300 27450 27600 27750 27900 28050 28200 28350 28500 28650 28800 28950 29100 29250 29400 29550 29700 29850 30000 30150 30300 30450 30600 30750 30900 31050 31200 31350 31500 31650 31800 31950 32100 32250 32400 32550 32700 32850 33000 33150 33300 33450 33600 33750 33900 34050 34200 34350 34500 34650 34800 34950 35100 35250 35400 35550 35700 35850 36000 36150 36300 36450 36600 36750 36900 37050 37200 37350 37500 37650 37800 37950 38100 38250 38400 38550 38700 38850 39000 39150 39300 39450 39600 39750 39900 40000] Valid from 1000 to 40000 K (and additionally 0 for pure full white)
    #define tonemapSaturation
        #define saturation 1 //[0 0.05 0.1 0.15 0.2 0.25 0.3 0.35 0.4 0.45 0.5 0.55 0.6 0.65 0.7 0.75 0.8 0.85 0.9 0.95 1 1.05 1.1 1.15 1.2 1.25 1.3 1.35 1.4 1.45 1.5 1.55 1.6 1.65 1.7 1.75 1.8 1.85 1.9 1.95 2]
    //#define FilmGrain
        #define filmGrain 1.00 //[0.01 0.02 0.03 0.04 0.05 0.06 0.07 0.08 0.09 0.10 0.20 0.30 0.40 0.50 0.60 0.70 0.80 0.90 1.00 1.20 1.50 1.75 2.00 2.25 2.50 2.75 3.00 3.25 3.50 3.75 4.00 4.25 4.50 4.75 5.00 5.50 6.00 6.50 7.00 7.50 8.00 8.50 9.00 9.50 10.00]
    //#define DOF //[experimental] From old Oceano and has issues, will be redone/fixed
        #define Focal 0.08 //[0.01 0.02 0.03 0.04 0.05 0.06 0.07 0.08 0.09 0.10 0.20 0.30 0.40 0.50 0.60 0.70 0.80 0.90 1.00 1.50 2.00 2.50 3.00 3.50 4.00 4.50 5.00 6.00 7.00 8.00 9.00 10.00 20.00 30.00 40.00 50.00 60.00 70.00 80.00 90.00 100.00]
    #define bloom
    #define bloomStrength 0.08 //[0.01 0.02 0.03 0.04 0.05 0.06 0.07 0.08 0.09 0.10 0.11 0.12 0.13 0.14 0.15 0.16 0.17 0.18 0.19 0.20]
    //#define screenSunGlare
    #define purkinjeShift


//Waving Foliage//
#define wavingFoliage
    #define windDirectionX     0.78  // [-1.0 -0.8 -0.6 -0.4 -0.2 0.0 0.2 0.4 0.6 0.78 0.8 1.0]
    #define windDirectionY     0.62  // [-1.0 -0.8 -0.6 -0.4 -0.2 0.0 0.2 0.4 0.62 0.6 0.8 1.0]
    #define foliageWindSpeed     0.55  // [0.1 0.2 0.3 0.4 0.55 0.7 0.9 1.2 1.5 2.0]
    #define foliageWindWaveLength 0.035 // [0.005 0.01 0.02 0.035 0.05 0.075 0.1 0.15]
    #define foliageWindSharpness 3.0   // [1.0 1.5 2.0 2.5 3.0 4.0 5.0 6.0 8.0]
    #define foliageWindFloor     0.25  // [0.0 0.1 0.15 0.2 0.25 0.3 0.4 0.5 0.6]
    #define foliageFlutterSpeed  2.2   // [0.5 1.0 1.5 2.0 2.2 2.5 3.0 4.0 5.0]
    #define foliageFlutterScale  0.9   // [0.2 0.4 0.6 0.8 0.9 1.2 1.5 2.0]


//Volumetric Clouds//
    #define VolumetricClouds
    #define cloudReflections
        #define cloudReflSteps 2 // [1 2 3 4 6 8]
    #define fakeCloudShadows    // Noise based cloud shadows on Distant Horizons terrain
    #define cloudShadows        // Shadows from the volumetric clouds, replaces the fake ones!q
        #define cloudShadowStrength 0.80 // [0.00 0.20 0.40 0.50 0.60 0.70 0.80 0.90 1.00] how much sunlight the clouds block
        // Cloud Quality
        #define cloudQuality 2 // [1 2 3 4 5]

        // Cloud Look
        #define cloudAltitude 300   //[0 50 100 150 200 250 300 350 400 450 500 550 600 650 700 750 800 850 900 950 1000] Altitude offset for the cloud layer, has a small performance impact
        
        #define cloudScale 0.0000060       // [0.0000040 0.0000050 0.0000060 0.0000070 0.0000080 0.0000100 0.0000120]
        #define cloudCoverage 0.35          // [0.00 0.05 0.06 0.07 0.08 0.09 0.10 0.11 0.12 0.13 0.14 0.15 0.16 0.17 0.18 0.19 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.60 0.70 0.80 0.90 1.00 1.25 1.50 1.75 2.00] cloud coverage
        #define cloudSeparation 1.00        // [0.40 0.50 0.60 0.70 0.80 0.90 1.00 1.25 1.50 1.75 2.00 2.25 2.50 3.00 3.50 4.00]
        #define cloudDensity 0.60      // [0.10 0.20 0.30 0.40 0.50 0.60 0.70 0.80 0.90 1.00] opacity
        #define cloudDetail 2.50       // [0.00 0.50 1.00 1.50 2.00 2.50 3.00 3.50 4.00] billow carve depth
        #define cloudSize 5.0          // [2.0 3.0 4.0 5.0 6.0 7.0 8.0 10.0] overall scale
        #define cloudThickness 3.0          // [0.25 0.50 0.75 1.0 1.5 2.0 2.5 3.0 3.5 4.0 5.0 6.0]

        #define cloudDetailCell 26.0        // [10.0 15.0 20.0 24.0 26.0 28.0 30.0 35.0 40.0]
        #define cloudDetailVaspect 0.80     // [0.40 0.50 0.60 0.70 0.80 0.90 1.00 1.20]

        #define cloudTopFall 1.0            // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0]
        #define cloudBaseFlat 0.24          // [0.00 0.08 0.16 0.24 0.32 0.40 0.50 0.60]
        #define cloudPlanetRadius 150000.0  // [75000.0 100000.0 150000.0 200000.0 300000.0] Horizon curvature, smaller = horizon clouds closer

        #define cloudPhysicalScattering     // Mie phase and multiple scattering octaves
        #define cloudBackScatter 0.20       // [0.00 0.10 0.20 0.25 0.30 0.35 0.40 0.50] Light scattered back toward the sun (clouds facing away from the sun)
        #define cloudMs 0.80        // [0.00 0.20 0.40 0.60 0.80 1.00 1.20 1.50] Multiple scattering fill
        #define cloudPowder 0.30    // [0.00 0.10 0.20 0.30 0.40 0.50 0.60 0.80 1.00] Powder/dark edge strength
        #define cloudSwirl 0.60     // [0.00 0.20 0.40 0.60 0.80 1.00 1.20 1.50] Billow swirl

        #define cloudSunBrightness 2.5      // [1.0 1.5 2.0 2.5 3.0 3.5 4.0 4.5 5.0 6.0 7.0 8.0 9.0 10.0] Sun brightness multiplier
        #define cloudAmbient 2.5            // [0.0 0.4 0.8 1.0 1.2 1.6 2.0 2.5 3.0]
        #define cloudAmbOcclusion 0.60      // [0.00 0.20 0.40 0.60 0.80 1.00] Ambient occlusion inside the clouds
        #define cloudHazeDist 7000.0        // [4000.0 5000.0 6000.0 7000.0 8000.0 10000.0 12000.0 16000.0] Night haze distance in m
        #define cloudWindSpeed 5            // [0 1 2 3 4 5 6 7 8 9 10 20 50 100 200 300 400 500] wind speed in m/s
        #define cloudEvolve 0.2     // [0.0 0.1 0.2 0.3 0.4 0.5 0.8 1.0] Shape change over time
        #define cloudSkyVariety 1.00        // [0.00 0.25 0.50 0.75 1.00] Rate of day to day weather and cloud height change
        #define cloudDailyCycle 1.00        // [0.00 0.25 0.50 0.75 1.00 1.50] Daily cloud cycle
        #define cloudDynamics 1.00          // [0.00 0.50 1.00 1.50 2.00] How visibly the cumulus change
        

//TO DO: add more dimension options, then add to user settings//
//Dimensions//
    //Nether//
        //#define NetherShadowMap
        #define netherHeatHaze
            #define heatSteps       4         // [4 8 12 16 24 32] ray-march samples through the heat volume
            #define riseDecay     0.70   // [0.60 0.70 0.80 0.85 0.88 0.90 0.92 0.94]
            #define riseSpread    0.30   // [0.05 0.10 0.15 0.22 0.30]
            #define riseBuoyancy  1.00   // [0.80 0.90 1.00 1.10]
            #define heatHazeStrength 1.0    // [0.5 1.0 1.5 2.0 3.0]
            #define heatHazeScale    0.32    // spatial frequency of the wobble
            #define heatHazeSpeed    1.5    // how fast it shimmers
    //End//


//misc//
    //#define overworldHeatHaze
    //#define defaultClouds
    //#define whiteWorld
    //#define alwaysPuddles
    #define grassHeight 0 //[0 0.05 0.1 0.15 0.2 0.25 0.3 0.35 0.4 0.45 0.5 0.55 0.6 0.65 0.7 0.75 0.8 0.85 0.9 0.95 1 1.05 1.1 1.15 1.2 1.25 1.3 1.35 1.4 1.45 1.5 1.55 1.6 1.65 1.7 1.75 1.8 1.85 1.9 1.95 2 2.05 2.1 2.15 2.2 2.25 2.3 2.35 2.4 2.45 2.5 2.55 2.6 2.65 2.7 2.75 2.8 2.85 2.9 2.95 3]


//// Dimension overrides ////
#if defined NETHER || defined END
    #undef volumetricLight      // no sun shafts / volumetric fog
    #undef BorderFog            // the dimension fog replaces it
    #undef rainReflection       // never rains here, so no puddles
#endif
#if defined NETHER
    #ifndef NetherShadowMap
        #undef shadowMap        // no sun in the Nether
    #endif
#endif


//// Render Scale ////
// gbuffers, deferred and composite to composite4 only draw the bottom left rsSize pixels, composite5 (TAA) upsamples it
// screen uv = 0..1 over the whole screen, for the projection matrices (positions, reprojection, SSR)
// buffer uv = 0..rsScale, where it is in the textures (texture reads, texelFetch, gl_FragCoord)
// full screen passes before TAA get texcoord in buffer uv
#if RENDER_SCALE_PCT < 100
    #define RENDER_SCALED

    // TAA_PHASES = jitter positions, 8 / scale^2 so every output pixel gets hit
    // RS_WG_* = workGroupsRender for the half, third and quarter res computes, with a little margin
    #if RENDER_SCALE_PCT == 50
        #define RENDER_SCALE 0.50
        #define TAA_PHASES 32
        #define RS_WG_HALF 0.26
        #define RS_WG_THIRD 0.177
        #define RS_WG_QUARTER 0.135
    #elif RENDER_SCALE_PCT == 58
        #define RENDER_SCALE 0.58
        #define TAA_PHASES 24
        #define RS_WG_HALF 0.30
        #define RS_WG_THIRD 0.204
        #define RS_WG_QUARTER 0.155
    #elif RENDER_SCALE_PCT == 67
        #define RENDER_SCALE 0.67
        #define TAA_PHASES 18
        #define RS_WG_HALF 0.345
        #define RS_WG_THIRD 0.234
        #define RS_WG_QUARTER 0.178
    #elif RENDER_SCALE_PCT == 75
        #define RENDER_SCALE 0.75
        #define TAA_PHASES 15
        #define RS_WG_HALF 0.385
        #define RS_WG_THIRD 0.26
        #define RS_WG_QUARTER 0.198
    #elif RENDER_SCALE_PCT == 80
        #define RENDER_SCALE 0.80
        #define TAA_PHASES 13
        #define RS_WG_HALF 0.41
        #define RS_WG_THIRD 0.277
        #define RS_WG_QUARTER 0.21
    #elif RENDER_SCALE_PCT == 85
        #define RENDER_SCALE 0.85
        #define TAA_PHASES 12
        #define RS_WG_HALF 0.435
        #define RS_WG_THIRD 0.294
        #define RS_WG_QUARTER 0.223
    #elif RENDER_SCALE_PCT == 90
        #define RENDER_SCALE 0.90
        #define TAA_PHASES 10
        #define RS_WG_HALF 0.46
        #define RS_WG_THIRD 0.31
        #define RS_WG_QUARTER 0.235
    #else // 70
        #define RENDER_SCALE 0.70
        #define TAA_PHASES 17
        #define RS_WG_HALF 0.36
        #define RS_WG_THIRD 0.244
        #define RS_WG_QUARTER 0.185
    #endif
    #ifdef fogLowRes
        #define RS_WG_FOG RS_WG_THIRD
    #else
        #define RS_WG_FOG RS_WG_HALF
    #endif

    // need viewWidth and viewHeight declared where they're used
    #define rsView vec2(viewWidth, viewHeight)
    // rendered pixels, always even so no 2x2 quad sits on the edge, +0.5371 so it never rounds on a .5
    #define rsSize (floor(rsView * (0.5 * RENDER_SCALE) + 0.5371) * 2.0)
    #define rsScale (rsSize / rsView)
    #define rsToScreen(uv) ((uv) / rsScale)
    #define rsToBuffer(uv) ((uv) * rsScale)
    // keeps bilinear taps inside the rendered region, same as clamp to edge at full res
    #define rsClampBuf(uv) clamp((uv), 0.5 / rsView, (rsSize - 0.5) / rsView)
    #define rsScreenTap(uv) rsClampBuf(rsToBuffer(uv))
    // for mip reads, stays far enough in that no mip texel touches the unrendered part
    #define rsLodTap(uv, lod) clamp(rsToBuffer(uv), 0.5 / rsView, (rsSize - 1.5 * exp2(ceil(lod))) / rsView)
    // clip space remap into the rendered region
    #define rsScaleClip(xy, w) ((xy) * rsScale + (rsScale - 1.0) * (w))
    // geometry past the right and top edge isn't clipped by the remap anymore, skip shading it
    #define RS_FRAG_CULL if (any(greaterThanEqual(gl_FragCoord.xy, rsSize))) discard;
    // screen uv of the current fragment in a geometry pass
    #define rsFragScreenUV (gl_FragCoord.xy / rsSize)
#else
    #define rsToScreen(uv) (uv)
    #define rsToBuffer(uv) (uv)
    #define rsClampBuf(uv) (uv)
    #define rsScreenTap(uv) (uv)
    #define rsLodTap(uv, lod) (uv)
    #define RS_FRAG_CULL
    #define rsFragScreenUV (gl_FragCoord.xy / vec2(viewWidth, viewHeight))
#endif
