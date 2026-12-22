#version 440
// The setup wizard's light: slow ribbons of the theme's colours, drawn over the frosted desktop.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;      // seconds
    float ratio;     // width / height
    float cover;     // how much of the desktop behind is hidden, 0..1
    float gain;      // brightness of the light
    vec4 base;
    vec4 light;
    vec4 second;
};

// one ribbon of light: bright along a slowly wandering line, soft above, softer below
float ribbon(vec2 p, float seed, float t, float width) {
    float line = 0.26 * sin(p.x * 1.15 + seed + t) + 0.09 * sin(p.x * 2.3 - t * 1.4 + seed * 2.3);
    float d = (p.y - line) / width;
    float body = 1.0 / (1.0 + d * d * (d < 0.0 ? 1.0 : 3.2));
    return body * body * (0.82 + 0.18 * sin(p.x * 3.1 + seed * 5.0 - t * 1.8));
}

void main() {
    vec2 p = vec2((qt_TexCoord0.x - 0.5) * ratio, qt_TexCoord0.y - 0.5) * 1.5;
    float t = time * 0.16;
    float a = ribbon(p - vec2(0.0, 0.30), 0.4, t, 0.42);
    float b = ribbon(vec2(-p.x, p.y) - vec2(0.3, -0.30), 2.7, t * 0.8, 0.36);
    float sweep = 0.55 + 0.45 * sin(p.x * 1.1 - t * 0.9);
    vec3 glow = light.rgb * a * mix(0.55, 1.0, sweep) + second.rgb * b * mix(1.0, 0.45, sweep) * 0.8;
    glow *= gain;
    // darker in the middle, where the text is, and in the corners
    float middle = exp(-dot(p * vec2(1.0, 1.25), p * vec2(1.0, 1.25)) * 2.6);
    float hide = clamp(cover * (0.62 + 0.75 * middle + 0.22 * dot(p, p)), 0.0, 0.9);
    glow *= 1.0 - 0.45 * middle;
    vec3 col = base.rgb * hide + glow * 0.55;
    // a little noise, or the wide gradients show steps
    float n = fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453);
    col += (n - 0.5) / 200.0;
    float alpha = clamp(hide + 0.30 * max(glow.r, max(glow.g, glow.b)), 0.0, 1.0);
    fragColor = vec4(clamp(col, vec3(0.0), vec3(alpha)), alpha) * qt_Opacity;
}
