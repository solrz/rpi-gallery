//!HOOK OUTPUT
//!BIND HOOKED
//!DESC Lenticular 3D - Optimized from s18

precision lowp float;

// --- Parameters ---
#define LINE_NUMBER 19.6401
#define OBLIQUITY 0.105
#define DEVIATION 3.589
#define SCREEN_W 1440.0
#define SCREEN_H 2560.0

// --- 3D Strength ---
#define THRESHOLD 30.0
#define PROTRUDE 0.0
#define DEPTH_INVERT 1.0

// --- Smart Pop Settings ---
#define POP_START 0.8
#define POP_STRENGTH 2.0
#define POP_SMOOTHNESS 0.75

// Precomputed constants
const float pitch = (SCREEN_W * 3.0) / LINE_NUMBER;
const float slope = OBLIQUITY * (SCREEN_H / SCREEN_W);
const float subp = 1.0 / (SCREEN_W * 3.0);
const float center = (DEVIATION / SCREEN_W) * pitch;
const float pop_start = POP_START - POP_SMOOTHNESS;
const float pop_end = POP_START + POP_SMOOTHNESS;

float deform_depth_smart(float d) {
    d = clamp(d, 0.0, 1.0);
    float t = clamp((d - pop_start) / (pop_end - pop_start), 0.0, 1.0);
    float mask = t * t * (3.0 - 2.0 * t);
    float boosted_depth = d + (mask * d * (POP_STRENGTH - 1.0));
    return clamp(boosted_depth, 0.0, 2.0);
}

vec4 sample_quilt(vec2 uv, float viewId) {
    // --- 1. Aspect ratio scaling ---
    float source_aspect = (input_size.x * 0.5) / input_size.y;
    float screen_aspect = target_size.x / target_size.y;
    
    vec2 scale = vec2(1.0);
    
    if (screen_aspect > source_aspect) {
        scale.x = screen_aspect / source_aspect;
    } else {
        scale.y = source_aspect / screen_aspect;
    }
    
    vec2 fittedUV = (uv - 0.5) * scale + 0.5;
    
    // --- 2. Edge handling ---
    float clampedY = clamp(fittedUV.y, 0.002, 0.998);
    float clampedX = clamp(fittedUV.x, 0.002, 0.998);
    vec2 baseUV = vec2(clampedX, clampedY);

    // --- 3. Sample depth ---
    vec2 depthUV = baseUV * vec2(0.5, 1.0) + vec2(0.5, 0.0);
    float depthVal = HOOKED_tex(depthUV).r;
    depthVal = deform_depth_smart(depthVal);

    // --- 4. Parallax offset ---
    float normalizedView = viewId;
    float thresh = ((normalizedView - 0.5) * 2.0 / THRESHOLD);
    float xOffset = (depthVal - (0.0 - PROTRUDE) - 0.5) * thresh * DEPTH_INVERT;

    // --- 5. Final UV ---
    vec2 finalUV_L = vec2(clampedX * 0.5 + xOffset, clampedY);
    finalUV_L.x = clamp(finalUV_L.x, 0.001, 0.499);
    
    return HOOKED_tex(finalUV_L);
}

vec4 hook() {
    vec2 screenUV = gl_FragCoord.xy / target_size;

    float z;

    // R channel
    z = (screenUV.x + screenUV.y * slope) * pitch - center;
    z = fract(z + 1.0);
    float r = sample_quilt(screenUV, z).r;

    // G channel
    z = (screenUV.x + subp + screenUV.y * slope) * pitch - center;
    z = fract(z + 1.0);
    float g = sample_quilt(screenUV, z).g;

    // B channel
    z = (screenUV.x + 2.0 * subp + screenUV.y * slope) * pitch - center;
    z = fract(z + 1.0);
    float b = sample_quilt(screenUV, z).b;

    return vec4(r, g, b, 1.0);
}
