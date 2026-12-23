#version 440
// The finish page: rays turning behind the check mark, and the wave that goes out from it.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float age;       // seconds since the page was won
    float hit;       // seconds since the last wave
    vec2 heart;      // where it comes from, 0..1
    vec2 area;       // size in pixels
    vec4 light;
    vec4 second;
};

float wave(float r, float t, float reach, float speed) {
    float at = reach * (1.0 - exp(-t * speed));
    float width = 0.008 + 0.05 * at;
    float d = (r - at) / width;
    // sharp in front, a trail behind
    float body = d > 0.0 ? exp(-d * d * 5.0) : exp(d * 1.5);
    return body * exp(-t * 2.6) * step(0.0, t);
}

void main() {
    vec2 p = (qt_TexCoord0 - heart) * area / area.y;
    float r = length(p);
    float ang = atan(p.y, p.x);
    float grow = 1.0 - exp(-age * 2.4);
    // whole numbers of rays, or there is a seam where the angle starts over
    float rays = pow(0.5 + 0.5 * sin(ang * 9.0 + age * 0.35), 2.5) * 0.65
               + pow(0.5 + 0.5 * sin(ang * 14.0 - age * 0.22 + 1.7), 4.0) * 0.5;
    rays *= smoothstep(0.05, 0.12, r) * exp(-r * mix(9.0, 3.6, grow)) * grow;
    float halo = exp(-r * r * 26.0) * 0.55 * grow;
    float flash = exp(-hit * 6.5) * exp(-r * r * 3.0);
    vec3 col = light.rgb * (rays * 0.62 + halo * 0.7)
             + mix(light.rgb, vec3(1.0), 0.45) * (wave(r, hit, 1.25, 1.9) * 1.1 + flash * 0.45)
             + second.rgb * wave(r, hit - 0.13, 0.95, 1.7) * 0.8;
    float n = fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453);
    col = max(col + (n - 0.5) / 200.0 * step(0.004, col.g), vec3(0.0));
    float alpha = clamp(max(col.r, max(col.g, col.b)) * 0.6, 0.0, 1.0);
    fragColor = vec4(min(col, vec3(1.0)), alpha) * qt_Opacity;
}
