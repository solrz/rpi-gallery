//!HOOK OUTPUT
//!BIND HOOKED
//!DESC Lenticular - Minimal

precision lowp float;

const float pitch = 220.122;
const float slope = 0.1867;
const float subp = 0.000231;
const float center = 0.5476;

vec4 hook() {
    vec2 uv = gl_FragCoord.xy / target_size;
    
    // Aspect fit
    float sy = ((input_size.x * 0.5) / input_size.y) / (target_size.x / target_size.y);
    float fy = (uv.y - 0.5) * sy + 0.5;
    
    if (fy < 0.0 || fy > 1.0) return vec4(0.0);
    
    float bz = (uv.x + uv.y * slope) * pitch - center;
    
    // Simple view selection - no depth parallax
    float z = fract(bz + subp * pitch);
    float x = uv.x * 0.5 + (z - 0.5) * 0.02;  // Fixed small parallax
    
    return HOOKED_tex(vec2(clamp(x, 0.001, 0.499), fy));
}
