#version 440
// A colour wheel: hue around, saturation outwards, at the brightness given.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float bright;
};
void main() {
    vec2 p = qt_TexCoord0 * 2.0 - 1.0;
    float r = length(p);
    float hue = atan(-p.y, p.x) / 6.2831853;
    vec3 rgb = clamp(abs(mod(hue * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
    vec3 col = mix(vec3(1.0), rgb, min(r, 1.0)) * bright;
    float a = clamp(0.5 + (1.0 - r) / fwidth(r), 0.0, 1.0);
    fragColor = vec4(col * a, a) * qt_Opacity;
}
