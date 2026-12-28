#version 440
// Pills that hold together like drops (Drops.qml): the union of up to 16 capsules in one colour,
// each joined to the one before it by a liquid neck as thick as its `neck` says (0: apart).
// After a change: /usr/lib/qt6/bin/qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -o drops.frag.qsb drops.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // The item's size in pixels.
    vec2 size;
    float count;
    // Four capsules each, one per column: centre x, centre y, half width, half height.
    mat4 a;
    mat4 b;
    mat4 c;
    mat4 d;
    // The necks, in pixels, in the capsules' order.
    mat4 necks;
    vec4 fill;
};

float capsule(vec2 p, vec4 s) {
    vec2 q = p - s.xy;
    return length(vec2(max(abs(q.x) - max(s.z - s.w, 0.0), 0.0), q.y)) - s.w;
}

float join(float x, float y, float k) {
    float h = max(k - abs(x - y), 0.0) / max(k, 0.001);
    return min(x, y) - h * h * k * 0.25;
}

void main() {
    vec2 p = qt_TexCoord0 * size;
    float dist = 1e5;
    float before = 1e5;
    for (int i = 0; i < 16; i++) {
        if (float(i) >= count)
            break;
        int m = i / 4;
        int n = i - 4 * m;
        vec4 s = m == 0 ? a[n] : m == 1 ? b[n] : m == 2 ? c[n] : d[n];
        float own = capsule(p, s);
        dist = min(dist, join(own, before, necks[m][n]));
        before = own;
    }
    fragColor = fill * clamp(0.5 - dist, 0.0, 1.0) * qt_Opacity;
}
