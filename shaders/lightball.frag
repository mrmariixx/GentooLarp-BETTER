#version 440
// The big volume readout: a soft ball of light that grows with the level and
// swells gently with the music, giving off wisps and sparks.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;      // seconds
    float level;     // 0..1
    float loud;      // 0..1, how loud the desktop is
    float kick;      // 1 when the level just moved, falling to 0
    float off;       // 1 = muted
    float ring;      // radius of the level ring, px
    vec2 dims;       // item size, px
    vec2 centre;     // px
    vec4 tint;
    vec4 s0;         // the sound's spectrum, ten bars
    vec4 s1;
    vec4 s2;
};

const float PI = 3.14159265;

float hash(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}
float noise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x),
               mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
    float v = 0.0, a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * noise(p);
        p = mat2(1.6, 1.2, -1.2, 1.6) * p + 7.3;
        a *= 0.5;
    }
    return v;
}

// The level ring: a faint track, the filled part with light running along it,
// and a glowing head. `a` is the angle from the top, clockwise, 0..1.
vec3 dial(vec2 p, float r, float a, vec3 color, vec3 hot) {
    float d = abs(r - ring);
    vec3 c = vec3(0.10) * smoothstep(2.2, 1.0, d);
    float full = clamp(level, 0.0, 1.0);
    // antialiased along the arc, in px
    float along = min(a, full - a) * 2.0 * PI * ring;
    float on = full >= 0.999 ? 1.0 : smoothstep(-0.8, 0.8, along);
    float run = 0.5 + 0.5 * sin((a * 3.0 - time * 0.55) * 2.0 * PI);
    float lit = 0.72 + 0.28 * run + 0.5 * kick;
    c += mix(color, hot, 0.35 * run) * on * lit * (smoothstep(2.6, 1.4, d) + 0.42 * exp(-d / 5.5) * smoothstep(-2.0, 14.0, full >= 0.999 ? 99.0 : along));
    vec2 head = ring * vec2(sin(full * 2.0 * PI), -cos(full * 2.0 * PI));
    float h = length(p - head);
    c += hot * smoothstep(4.6, 3.2, h) + color * exp(-h / 7.0) * (0.55 + 0.6 * kick);
    return c;
}

// Light that never ends in a hard edge at the border of the item
vec4 finish(vec3 c) {
    vec2 px = qt_TexCoord0 * dims;
    vec2 e = min(px, dims - px);
    vec2 far = (px - centre) / (dims * 0.5);
    c *= smoothstep(0.0, 30.0, min(e.x, e.y)) * smoothstep(1.12, 0.45, length(far));
    c = 1.0 - exp(-c * 1.35);                               // bright parts roll off softly
    c += (hash(px + fract(time)) - 0.5) / 255.0;            // hides banding
    c = max(c, 0.0);
    return vec4(c, max(c.r, max(c.g, c.b))) * qt_Opacity;
}

// The bars blended into one soft curve
float spectrum(float x) {
    vec4 at = vec4(clamp(x, 0.0, 1.0) * 9.0) - vec4(0.0, 1.0, 2.0, 3.0);
    vec4 b = at - 4.0, c = at - 8.0;
    return (dot(s0, exp(-at * at * 0.55)) + dot(s1, exp(-b * b * 0.55)) + dot(s2, exp(-c * c * 0.55))) / 2.39;
}

void main() {
    vec2 p = qt_TexCoord0 * dims - centre;
    float r = length(p);
    vec2 dir = p / max(r, 0.001);
    float a = fract(atan(p.x, -p.y) / (2.0 * PI) + 1.0);
    float lv = clamp(level, 0.0, 1.1);
    float live = 1.0 - off;
    vec3 color = tint.rgb;
    vec3 hot = mix(color, vec3(1.0), 0.72);

    // Outline: slow swell, plus the spectrum mirrored left and right, bass at the bottom
    float side = 1.0 - abs(a * 2.0 - 1.0);                  // 0 at the top, 1 at the bottom
    float sound = spectrum(1.0 - side) * live;
    float th = a * 2.0 * PI;
    float swell = 0.6 * sin(th * 2.0 + time * 0.8) + 0.4 * sin(th * 3.0 - time * 1.1);
    float R = mix(15.0, 46.0, lv);
    R += swell * (0.6 + 1.2 * lv) + sound * (3.0 + 8.0 * lv) + loud * live * (2.0 + 3.0 * lv);
    float d = r - R;

    vec3 c = vec3(0.0);

    // Glow around it
    float reach = 9.0 + 15.0 * lv + 14.0 * loud * live + 6.0 * kick;
    float out_ = max(d, 0.0);
    c += color * (0.75 * exp(-out_ / reach) + 0.22 * exp(-out_ / (reach * 2.8))) * mix(1.0, 0.7, off);
    // wisps drifting off the surface
    float wisp = fbm(vec2(dir * 2.4 + vec2(0.0, time * 0.15)) + r * 0.028 - time * 0.32);
    c += color * smoothstep(0.42, 0.85, wisp) * exp(-out_ / (reach * 1.7)) * (0.55 + 0.9 * loud * live);

    // Sparks
    for (int i = 0; i < 16; i++) {
        float h = hash(vec2(float(i), 3.7)), k = hash(vec2(float(i), 9.1));
        float t = fract(time * (0.10 + 0.14 * k) + h);
        float turn = h * 2.0 * PI + time * (k - 0.5) * 0.9;
        vec2 s = vec2(cos(turn), sin(turn)) * mix(R * 0.9, ring + 26.0, t);
        float twinkle = 0.6 + 0.4 * sin(time * (3.0 + 4.0 * k) + h * 40.0);
        c += hot * exp(-length(p - s) / (0.9 + 0.9 * k)) * sin(t * PI) * twinkle * live * (0.25 + 0.9 * lv);
    }

    // The ball itself: brightest in the middle, melting into its own glow, with
    // slow currents of light inside. They keep their size while the ball grows.
    float m = clamp(r / R, 0.0, 1.0);
    vec2 f = p * 0.030;
    f += 0.55 * vec2(sin(f.y * 2.1 + time * 0.70), sin(f.x * 2.3 - time * 0.60));
    f += 0.35 * vec2(sin(f.y * 3.1 - time * 0.45), sin(f.x * 2.7 + time * 0.55));
    float current = 0.5 + 0.25 * sin(f.x * 2.4 + time * 0.5) + 0.25 * sin(f.y * 2.6 - time * 0.4);
    float core = 1.0 - smoothstep(0.0, 1.0, m);
    vec3 body = color * (0.62 + 0.55 * current);
    body += hot * core * (0.55 + 0.45 * current + 0.5 * loud * live + 0.25 * kick) * mix(1.0, 0.35, off);
    body += mix(color, hot, 0.4) * smoothstep(0.55, 1.0, m) * 0.22;
    c = mix(c, body, smoothstep(3.0, -7.0, d));

    c += dial(p, r, a, color, hot);
    fragColor = finish(c);
}
