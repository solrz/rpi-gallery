//!HOOK MAIN
//!BIND HOOKED
//!WIDTH 720
//!HEIGHT 1280
//!DESC Lenticular 3D - Render at 720x1280

precision lowp float;

#define LINE_NUMBER 9.82
#define OBLIQUITY 0.105
#define DEVIATION 3.589
#define SCREEN_W 720.0
#define SCREEN_H 1280.0
#define THRESHOLD 30.0
#define DEPTH_INVERT 1.0

const float pitch = (SCREEN_W * 3.0) / LINE_NUMBER;
const float slope = OBLIQUITY * (SCREEN_H / SCREEN_W);
const float subp = 1.0 / (SCREEN_W * 3.0);
const float center = (DEVIATION / SCREEN_W) * pitch;
const float inv_thresh = 2.0 / THRESHOLD;

vec4 hook() {
    vec2 uv = gl_FragCoord.xy / vec2(720.0, 1280.0);
    
    float sy = ((HOOKED_size.x * 0.5) / HOOKED_size.y) / (720.0 / 1280.0);
    float fy = (uv.y - 0.5) * sy + 0.5;
    
    if (fy < 0.0 || fy > 1.0) return vec4(0.0);
    
    float bx = uv.x * 0.5;
    float d = HOOKED_tex(vec2(bx + 0.5, fy)).r;
    float dt = (d - 0.5) * inv_thresh;
    
    float bz = (uv.x + uv.y * slope) * pitch - center;
    
    float zr = fract(bz);
    float zg = fract(bz + subp * pitch);
    float zb = fract(bz + subp * pitch * 2.0);
    
    vec3 col;
    col.r = HOOKED_tex(vec2(clamp(bx + dt * (zr - 0.5), 0.001, 0.499), fy)).r;
    col.g = HOOKED_tex(vec2(clamp(bx + dt * (zg - 0.5), 0.001, 0.499), fy)).g;
    col.b = HOOKED_tex(vec2(clamp(bx + dt * (zb - 0.5), 0.001, 0.499), fy)).b;
    
    return vec4(col, 1.0);
}
