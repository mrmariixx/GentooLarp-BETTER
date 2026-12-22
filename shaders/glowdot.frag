#version 440
// The brightness dot on the bar: a dim ember that grows into a white-hot point
// of light in a wide glow. Sized in px around the middle of the item.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float level;     // 0..1
    float kick;      // 1 when the level just moved, falling to 0
    float hover;     // 0..1
    float size;      // item size, px
    float aa;        // size of a device pixel, px
};

void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * size;
    float lv = clamp(level, 0.0, 1.1);
    float r = length(p);
    vec3 color = mix(vec3(0.86, 0.42, 0.16), vec3(1.0, 0.76, 0.26), smoothstep(0.0, 0.6, lv));
    vec3 hot = mix(color, vec3(1.0, 0.96, 0.84), 0.15 + 0.75 * lv);

    float R = mix(2.6, 6.2, lv) + 0.5 * hover + 0.9 * kick;
    float d = max(r - R, 0.0);
    float disc = smoothstep(aa, -aa, r - R);

    // a tight bloom hugging the dot, and a wide soft one
    float glow = exp(-d / (1.3 + 1.7 * lv + 0.8 * kick)) * (0.25 + 0.50 * lv + 0.20 * kick)
               + exp(-d / (2.5 + 5.5 * lv + 2.5 * kick)) * (0.10 + 0.42 * lv + 0.12 * hover + 0.25 * kick);
    glow = min(glow, 1.0) * smoothstep(size * 0.5, size * 0.22, r);

    // white in the middle, its own colour towards the edge
    float heart = 1.0 - smoothstep(0.0, 1.0, r / R);
    vec3 body = mix(color, hot, clamp(0.35 + heart, 0.0, 1.0)) * (0.80 + 0.20 * lv);
    vec3 c = mix(color * glow, body, disc);
    float a = mix(glow, 1.0, disc);
    fragColor = vec4(min(c, vec3(a)), a) * qt_Opacity;
}
