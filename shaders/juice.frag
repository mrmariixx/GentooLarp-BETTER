#version 440
// The full part of the battery pill: one flat colour with a wavy front.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float level;     // 0..1
    float time;      // seconds
    float stir;      // how high the waves are
    vec2 area;       // size in pixels
    vec4 juice;
};

void main() {
    vec2 p = qt_TexCoord0 * area;
    float r = area.y * 0.5;
    vec2 q = abs(p - area * 0.5) - (area * 0.5 - r);
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    float px = fwidth(d);
    float inside = clamp(0.5 - d / px, 0.0, 1.0);

    float room = smoothstep(0.0, 0.08, level) * smoothstep(1.0, 0.92, level);
    float front = level * area.x;
    front += stir * room * 1.7 * sin(p.y * 0.34 + time * 2.4);
    float wet = clamp(0.5 + (front - p.x) / px, 0.0, 1.0);
    fragColor = vec4(juice.rgb, 1.0) * wet * inside * qt_Opacity;
}
