#version 440
// Wallpaper transitions for WallpaperFade.qml. Draws the new wallpaper's first
// frame (premultiplied) over the live old one; `mode` picks the effect and
// `progress` runs 0 -> 1. At 1 every effect covers the screen completely.
//   0 fade  1 circle  2 ripple  3 burn  4 glitch  5 wipe  6 pixel  7 paint
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float mode;
    float seed;
    vec2 dims;      // layer size in pixels
    vec2 origin;    // 0..1, where circle/ripple start
    vec4 accent;    // theme accent (rim colour)
    vec4 glow;      // light theme colour (hot core)
};
layout(binding = 1) uniform sampler2D source;

const float PI = 3.14159265;

float hash(vec2 p) {
    p = fract(p * vec2(123.34, 456.21) + seed);
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}
float noise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x),
               mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) {
    float v = 0.0, a = 0.5;
    for (int i = 0; i < 5; i++) { v += a * noise(p); p = p * 2.03 + 17.1; a *= 0.5; }
    return v;
}
vec4 tex(vec2 uv) { return texture(source, clamp(uv, 0.0, 1.0)); }

void main() {
    vec2 uv = qt_TexCoord0;
    float p = clamp(progress, 0.0, 1.0);
    float aspect = dims.x / dims.y;
    vec2 q = vec2(uv.x * aspect, uv.y);          // isotropic coords
    vec3 acc = accent.rgb, hot = glow.rgb;

    float mask = 0.0;        // how much of the new wallpaper shows
    vec2 suv = uv;           // where to sample it
    vec3 add = vec3(0.0);    // light drawn on top (additive)
    float shade = 0.0;       // darkening of the old wallpaper (burn char)
    vec4 col;

    int m = int(mode + 0.5);
    if (m == 1 || m == 2) {
        // ---- circle / ripple: grows out of `origin` ----
        vec2 o = vec2(origin.x * aspect, origin.y);
        float far = max(max(length(o), length(o - vec2(aspect, 0.0))),
                        max(length(o - vec2(0.0, 1.0)), length(o - vec2(aspect, 1.0))));
        vec2 dv = q - o;
        float dist = length(dv);
        vec2 dir = dist > 1e-4 ? dv / dist : vec2(0.0);
        float e = p * p * (3.0 - 2.0 * p);
        float r = e * (far + 0.12);
        float fade = 1.0 - smoothstep(0.75, 1.0, p);
        if (m == 1) {
            float d = dist - r;
            mask = 1.0 - smoothstep(-0.004, 0.004, d);
            // Lens bulge just inside the rim.
            float lens = exp(min(d, 0.0) * 22.0) * mask;
            suv = uv - vec2(dir.x / aspect, dir.y) * 0.035 * lens * fade;
            float ring = exp(-abs(d) * 55.0);
            add = (acc * ring * 1.3 + hot * exp(-abs(d) * 220.0) * 0.9) * fade;
        } else {
            float ang = atan(dv.y, dv.x);
            float wob = 0.018 * sin(ang * 9.0 + p * 14.0) + 0.01 * sin(ang * 23.0 - p * 9.0);
            float d = dist - r + wob * fade * smoothstep(0.0, 0.25, r);
            mask = 1.0 - smoothstep(-0.006, 0.006, d);
            // Water rings trailing the front.
            float behind = max(r - dist, 0.0);
            float wave = sin(behind * 70.0 - p * 30.0) * exp(-behind * 5.0);
            suv = uv + vec2(dir.x / aspect, dir.y) * wave * 0.012 * fade;
            float crest = 0.5 + 0.5 * wave;
            add = acc * exp(-abs(d) * 40.0) * 1.1 * fade
                + hot * crest * exp(-behind * 8.0) * 0.12 * fade * mask
                + hot * exp(-abs(d) * 160.0) * 0.6 * fade;
        }
    } else if (m == 3) {
        // ---- burn: noise dissolve with ember edges and char ahead of it ----
        float n = fbm(q * 2.6 + seed * 10.0) * 0.85 + 0.15 * (1.0 - uv.y);
        float t = mix(0.08, 1.15, p);
        float e = t - n;
        mask = smoothstep(0.0, 0.025, e);
        float ember = exp(-abs(e - 0.012) * 70.0);
        float sparks = step(0.985, hash(floor(uv * dims / 3.0) + floor(p * 40.0))) * exp(-abs(e) * 30.0);
        float fade = 1.0 - smoothstep(0.85, 1.0, p);
        add = (mix(acc, hot, ember) * ember * 1.6 + hot * sparks * 1.5) * fade;
        shade = smoothstep(-0.09, 0.0, e) * (1.0 - mask) * 0.85;
    } else if (m == 4) {
        // ---- glitch: blocky reveal, torn rows, RGB split ----
        float rows = 46.0;
        float row = floor(uv.y * rows);
        float tick = floor(p * 24.0);
        float tear = sin(PI * p);
        float shift = (hash(vec2(row, tick)) - 0.5) * 0.12 * tear
                    * step(0.55, hash(vec2(row * 1.7, tick + 3.0)));
        vec2 guv = vec2(uv.x + shift, uv.y);
        vec2 cell = floor(vec2(guv.x * 14.0, uv.y * rows / 3.0));
        float h = hash(cell + 0.37);
        float th = p * 1.35 - 0.2;
        mask = step(h, th);
        float split = 0.012 * tear;
        col = vec4(tex(guv + vec2(split, 0.0)).r, tex(guv).g, tex(guv - vec2(split, 0.0)).b, 1.0);
        // Blocks about to flip flash the accent; scanlines over everything.
        float flash = step(h, th + 0.08) * (1.0 - mask) * step(0.5, hash(cell + tick));
        float scan = 0.5 + 0.5 * sin(uv.y * dims.y * 1.5);
        add = acc * flash * 0.9 * tear + hot * scan * 0.05 * tear * mask;
        fragColor = (col * mask + vec4(add, 0.0) + vec4(acc * flash * 0.4 * tear, flash * 0.4 * tear)) * qt_Opacity;
        return;
    } else if (m == 5) {
        // ---- wipe: angled sweep with a light streak and frayed edge ----
        vec2 dirv = normalize(vec2(1.0, 0.45));
        float s = dot(q, dirv) / dot(vec2(aspect, 1.0), dirv);
        float e = p * p * (3.0 - 2.0 * p);
        float edge = mix(-0.12, 1.12, e);
        float fray = (fbm(vec2(dot(q, vec2(-dirv.y, dirv.x)) * 8.0, p * 3.0)) - 0.5) * 0.04;
        float d = s - edge + fray;
        mask = 1.0 - smoothstep(-0.01, 0.01, d);
        suv = uv - vec2(0.02 * exp(-abs(d) * 30.0) * mask, 0.0);
        add = acc * exp(-abs(d) * 25.0) * 0.9 + hot * exp(-abs(d) * 140.0) * 0.8;
    } else if (m == 6) {
        // ---- pixel: random mosaic tiles flip in, then resolve to sharp ----
        float big = 72.0;
        vec2 tile = floor(uv * dims / big);
        float h = hash(tile);
        mask = smoothstep(h - 0.03, h + 0.03, p * 1.7);
        float px = mix(big, 1.0, smoothstep(0.4, 1.0, p));
        suv = (floor(uv * dims / px) + 0.5) * px / dims;
        float pop = exp(-abs(p * 1.7 - h) * 25.0);
        add = acc * pop * 0.5 * (1.0 - smoothstep(0.5, 0.75, p));
    } else if (m == 7) {
        // ---- paint: drops land here and there, spread as ragged grains and run together ----
        float grain = max(3.0, round(dims.y / 270.0));
        vec2 cell = floor(uv * dims / grain);
        vec2 w = (cell + 0.5) * grain / dims.y;
        vec2 bent = w + 0.14 * vec2(fbm(w * 5.0) - 0.5, fbm(w * 5.0 + 31.7) - 0.5);
        // when it gets here: from where it began, or from a nearer drop that fell later
        float when = length(bent - vec2(origin.x * aspect, origin.y)) * 0.62;
        vec2 home = floor(bent * 2.6);
        for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
            vec2 g = home + vec2(i, j);
            vec2 drop = (g + 0.2 + 0.6 * vec2(hash(g + 5.3), hash(g + 9.1))) / 2.6;
            when = min(when, 0.18 + 0.42 * hash(g + 2.7) + length(bent - drop) * 0.95);
        }
        when = clamp(when * (0.8 + 0.4 * fbm(w * 11.0)) + 0.03 * (hash(cell) - 0.5), 0.0, 0.96);
        float since = p * 1.02 - when;
        mask = step(0.0, since);
        float wet = mask * exp(-max(since, 0.0) * 34.0) * (0.5 + 0.5 * hash(cell + 3.9));
        add = mix(acc, hot, 0.25) * wet * 0.8 * (1.0 - smoothstep(0.9, 1.0, p));
    } else {
        // ---- fade: settle in from a slight zoom ----
        mask = p;
        suv = (uv - 0.5) / (1.0 + 0.045 * (1.0 - p)) + 0.5;
    }

    col = tex(suv) * mask;
    col.rgb += add;
    col.a = max(col.a, shade);
    fragColor = col * qt_Opacity;
}
