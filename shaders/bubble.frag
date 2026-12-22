#version 440
// The setup wizard's help bubble: a drop of glass that wells out of the "?" and stays joined to it.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;      // seconds
    float unit;      // pixels per design pixel
    float corner;    // of the box
    float dotSize;   // radius of the "?"
    float stir;      // how much it wobbles, 0 at rest
    float solid;     // opacity of the glass
    vec2 area;       // size in pixels
    vec2 spot;       // middle of the "?"
    vec4 box;        // middle and half size
    vec4 room;
    vec4 light;
    vec4 second;
};

float melt(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float shape(vec2 p) {
    float drop = length(p - spot) - dotSize;
    vec2 q = abs(p - box.xy) - (box.zw - corner);
    float glass = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner;
    // the neck: thin in the middle, wide where it leaves the drop and enters the glass
    float reach = max(box.w - corner, 0.0);
    vec2 a = spot, b = vec2(box.x - box.z + 5.0 * unit, clamp(spot.y, box.y - reach, box.y + reach));
    vec2 ab = b - a;
    float h = clamp(dot(p - a, ab) / max(dot(ab, ab), 1.0), 0.0, 1.0);
    float neck = length(p - a - ab * h) - unit * mix(5.0, 6.5, h) + unit * 2.6 * sin(3.1416 * h);
    // they flow into each other, but less while they lie on top of each other: that would swell the drop
    float apart = smoothstep(0.0, 34.0, box.z / unit - 9.0) + 0.001;
    float d = melt(melt(drop, neck, 9.0 * unit * apart), glass, 20.0 * unit * apart);
    float turn = atan(p.y - box.y, p.x - box.x);
    return d + stir * unit * (sin(turn * 2.0 + time * 8.0) + 0.6 * sin(turn * 3.0 - time * 6.0));
}

void main() {
    vec2 p = qt_TexCoord0 * area;
    float d = shape(p);
    if (d > 34.0 * unit) { fragColor = vec4(0.0); return; }
    float e = 0.8;
    vec2 n = vec2(shape(p + vec2(e, 0.0)) - d, shape(p + vec2(0.0, e)) - d) / e;
    float inside = clamp(0.5 - d, 0.0, 1.0);

    // the glass, with slow light inside it
    vec2 u = (p - box.xy) / max(box.z, 1.0);
    float wave = 0.5 + 0.5 * sin(u.x * 2.4 + 1.3 * sin(u.y * 2.0 + time * 0.5) - time * 0.7);
    float lower = smoothstep(-0.7, 0.9, u.y * box.z / max(box.w, 1.0));
    vec3 col = room.rgb + light.rgb * (0.05 + 0.16 * lower * wave) + second.rgb * 0.10 * (1.0 - lower) * (1.0 - wave);
    // lit up near the "?", and the light runs along the neck
    float near = clamp(1.0 - (length(p - spot) - dotSize) / max(distance(spot, vec2(box.x - box.z, spot.y)) * 1.35, 1.0), 0.0, 1.0);
    near *= near * (3.0 - 2.0 * near);
    col = mix(col, light.rgb, near);
    float a = mix(solid, 1.0, near);
    // light caught by the edge: strong above, faint below
    float up = 0.5 + 0.5 * dot(n, normalize(vec2(-0.45, -1.0)));
    float rim = smoothstep(-1.9 * unit, -0.3 * unit, d);
    col += mix(light.rgb, vec3(1.0), 0.45) * rim * (0.12 + 0.55 * up * up);
    col += mix(light.rgb, vec3(1.0), 0.3) * exp(d / (7.0 * unit)) * (0.03 + 0.13 * up * up) * (1.0 - near);

    // around it: a shadow to stand off bright wallpapers, and a glow
    float far = max(d, 0.0);
    float fade = 1.0 - smoothstep(20.0 * unit, 34.0 * unit, far);
    float shade = 0.26 * exp(-far / (11.0 * unit)) * fade;
    vec3 glow = light.rgb * 0.24 * exp(-far / (8.0 * unit)) * fade;
    vec4 outer = vec4(glow, shade);
    fragColor = mix(outer, vec4(min(col, vec3(1.0)) * a, a), inside) * qt_Opacity;
}
