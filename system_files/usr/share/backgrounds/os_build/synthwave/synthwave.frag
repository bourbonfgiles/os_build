#version 440
// Animated synthwave wallpaper for Quickshell, over back.png and aux.png (from
// wallpaper/synthwave.py). Draws what moves: twinkling stars,
// the sun with its gaps drifting down, the grid rolling towards you, and a slow
// pulse on the horizon and mountain rims. Sizes follow synthwave.py, in px.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time; // seconds
    vec2 res;   // px
};
layout(binding = 1) uniform sampler2D back;
layout(binding = 2) uniform sampler2D aux; // R mountain cover, G far rim, B near rim

const vec3 YELLOW = vec3(0xE6, 0xC3, 0x84) / 255.0;
const vec3 ORANGE = vec3(0xFF, 0xA0, 0x66) / 255.0;
const vec3 RED    = vec3(0xE4, 0x68, 0x76) / 255.0;
const vec3 PURPLE = vec3(0x95, 0x7F, 0xB8) / 255.0;
const vec3 BLUE   = vec3(0x7E, 0x9C, 0xD8) / 255.0;
const vec3 FG     = vec3(0xDC, 0xD7, 0xBA) / 255.0;

// Everything repeats every LOOP s, so time can wrap (Wallpaper.qml) and keep
// float precision however long the machine is up.
const float LOOP       = 60.0;
const float TAU        = 6.2832;
const float GRID_SPEED = 36.0 / LOOP; // rows a second
const float SUN_SPEED  = 15.0 / LOOP; // stripe bands a second
const float PULSE      = 6.0 / LOOP;  // pulses a second
const float STAR_CELL  = 24.0; // px; one star at most per cell

uint hash(uvec2 v) {
    uint h = v.x * 1664525u + v.y * 1013904223u;
    h ^= h >> 16; h *= 0x7feb352du; h ^= h >> 15; h *= 0x846ca68bu; h ^= h >> 16;
    return h;
}
float rnd(uvec2 c, uint k) { return float(hash(c + uvec2(k * 7919u, k * 104729u)) & 0xffffffu) / 16777216.0; }

// A line's glow: synthwave.py's Gaussian blur of a w px line, at d px.
float glow(float d, float w, float sigma) {
    return w / (2.5066 * sigma) * exp(-d * d / (2.0 * sigma * sigma));
}

void main() {
    vec2 p = qt_TexCoord0 * res;
    float W = res.x, H = res.y;
    float HZ = H * 0.6, cx = W * 0.5;
    vec3 col = texture(back, qt_TexCoord0).rgb;
    vec3 a = texture(aux, qt_TexCoord0).rgb;
    float open = 1.0 - a.r; // sky, not mountain

    // Stars: fewer and dimmer towards the horizon; about half twinkle.
    if (p.y < HZ * 0.85) {
        uvec2 c = uvec2(p / STAR_CELL);
        float fy = (float(c.y) + 0.5) * STAR_CELL / (HZ * 0.85);
        if (rnd(c, 0u) < 0.42 * (1.0 - 0.6 * fy)) {
            float r = rnd(c, 1u) < 0.5 ? 1.0 : (rnd(c, 2u) < 0.5 ? 1.5 : 2.0);
            vec2 sp = (vec2(c) + 0.15 + 0.7 * vec2(rnd(c, 3u), rnd(c, 4u))) * STAR_CELL;
            float cov = clamp(r - length(p - sp) + 0.5, 0.0, 1.0);
            float b = mix(1.0, 0.3, sp.y / HZ) * mix(0.4, 1.0, rnd(c, 5u));
            if (rnd(c, 6u) < 0.5)
                b *= 0.6 + 0.4 * sin(TAU * (time * floor(mix(6.0, 20.0, rnd(c, 7u))) / LOOP + rnd(c, 8u)));
            col += mix(FG, BLUE, rnd(c, 9u)) * b * cov * open;
        }
    }

    // Sun: yellow to orange to red; the gaps open below 36% and drift down.
    float R = H * 0.3, sy0 = HZ - R * 0.3, top = sy0 - R;
    float dist = length(p - vec2(cx, sy0));
    if (dist < R + 1.0 && p.y < HZ + 1.0) {
        float f = (p.y - top) / (2.0 * R);
        float fv = clamp((p.y - top) / (HZ - top), 0.0, 1.0);
        vec3 sun = fv < 0.5 ? mix(YELLOW, ORANGE, fv / 0.5) : mix(ORANGE, RED, (fv - 0.5) / 0.5);
        float band = R * 0.085;
        float ph = mod(p.y - (sy0 - R * 0.05) - time * SUN_SPEED * band, band);
        float gw = clamp((f - 0.36) * 2.0, 0.0, 0.6) * band;
        float gap = gw > 0.0 ? clamp(gw - ph + 0.5, 0.0, 1.0) * clamp(ph + 0.5, 0.0, 1.0) : 0.0;
        float cov = clamp(R - dist + 0.5, 0.0, 1.0) * clamp(HZ - p.y, 0.0, 1.0) * (1.0 - gap) * open;
        col = mix(col, sun + a.g * PURPLE + a.b * BLUE, cov);
    }

    // Grid: rows (z) close in towards the horizon and roll towards you;
    // columns (i) fan out from the vanishing point.
    if (p.y > HZ) {
        float s = (p.y - HZ) / (H - HZ);
        float t = s / 0.98;
        float zz = (1.0 / t - 0.35) / 0.55 + time * GRID_SPEED;
        float dzz = 1.0 / (0.55 * t * t * 0.98 * (H - HZ)); // rows per px
        float tc = min(1.0, t);
        float wr = 1.0 + 2.0 * tc;
        float dr = abs(fract(zz + 0.5) - 0.5) / dzz;
        // Where rows are closer than a few px, fade to their average.
        float rowCov = mix(clamp(wr * 0.5 - dr + 0.5, 0.0, 1.0), min(1.0, wr * dzz), smoothstep(0.15, 0.4, dzz));
        vec3 rowC = mix(PURPLE, BLUE, tc) * mix(0.25, 1.0, min(1.0, t * 1.6));

        float k = W * (0.0025 + 0.0675 * s); // px between columns
        float fi = (p.x - cx) / k;
        float slope = round(fi) * W * 0.0675 / (H - HZ);
        float dc = abs(fi - round(fi)) * k / sqrt(1.0 + slope * slope);
        vec3 colC = mix(PURPLE, BLUE, 0.4) * 0.85;

        float fade = pow(clamp(s / 0.35, 0.0, 1.0), 1.2);
        col += 1.3 * fade * (rowC * glow(dr, wr, 5.0) * (1.0 - smoothstep(0.15, 0.4, dzz)) + colC * glow(dc, 2.0, 5.0));
        col = max(col, fade * max(rowC * rowCov, colC * clamp(1.5 - dc, 0.0, 1.0)));
    }

    // Horizon line and mountain rims, pulsing gently.
    float pulse = 0.5 + 0.5 * sin(TAU * time * PULSE);
    vec3 hc = mix(RED, PURPLE, 0.4);
    float dh = abs(p.y - HZ);
    col += hc * 1.2 * glow(dh, 2.0, 10.0) * (0.8 + 0.6 * pulse);
    col = max(col, hc * clamp(1.5 - dh, 0.0, 1.0));
    col += (a.g * PURPLE + a.b * BLUE) * 0.35 * pulse;

    // Vignette.
    vec2 q = (p - res * 0.5) / (res * 0.5);
    col *= 1.0 - 0.175 * q.x * q.x - 0.25 * q.y * q.y;
    fragColor = vec4(col, 1.0) * qt_Opacity;
}
