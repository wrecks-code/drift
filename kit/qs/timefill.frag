#version 440
// A popup's time left drawn across the whole card (TimeFill.qml), drained from the right to the
// left as the time runs out. Three looks:
//   0 water  calm water up to a gentle waterline: two sines rolling down the card on the item's
//            own clock, reaching half the edge's reach, a faint glow behind it that fades
//            over that reach (no hard line through text)
//   1 light  a soft light, faint at the left and brightest just behind a slanted edge
//   2 tint   a plain tint whose straight edge is blurred wide
// After a change: /usr/lib/qt6/bin/qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -o timefill.frag.qsb timefill.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // The card's size and corner radius in pixels.
    vec2 size;
    float radius;
    // Where the edge sits, in pixels from the left, and how far it reaches to either side.
    float line;
    float amp;
    // The wave's phase in radians (water only): its own roll plus the host's phase.
    float wave;
    // The fill and its edge (body, rim), premultiplied as Qt hands colours in.
    vec4 body;
    vec4 rim;
    float look;
};

// Distance to a rounded box, negative inside.
float box(vec2 p, vec2 half_, float r) {
    vec2 q = abs(p) - half_ + vec2(r);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void main() {
    vec2 p = qt_TexCoord0 * size;
    float y = p.y / max(size.y, 1.0);
    float clip = clamp(0.5 - box(p - size * 0.5, size * 0.5, radius), 0.0, 1.0);
    vec4 o;
    if (look < 0.5) {
        float x = line + 0.5 * amp * (0.62 * sin(6.2831853 * y * 0.8 + wave) + 0.38 * sin(6.2831853 * y * 1.7 - 0.6 * wave + 1.3));
        float d = x - p.x;
        float inside = smoothstep(-1.0, 1.0, d);
        float crest = 0.35 * inside * exp(-max(d, 0.0) / max(amp, 1.0));
        o = rim * crest + body * inside * (1.0 - rim.a * crest);
    } else if (look < 1.5) {
        float x = line + amp * 2.0 * (0.5 - y);
        float d = x - p.x;
        float behind = clamp(1.0 - d / max(size.x * 0.6, 1.0), 0.0, 1.0);
        float glow = d >= 0.0 ? 0.55 + 0.45 * behind * behind : exp(d / (amp * 1.5));
        o = body * glow + rim * smoothstep(amp * 3.0, 0.0, abs(d)) * 0.4;
    } else {
        float d = line - p.x;
        o = body * smoothstep(-amp * 3.0, amp * 3.0, d);
    }
    fragColor = o * clip * qt_Opacity;
}
