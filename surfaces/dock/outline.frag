#version 440
// The focused app's outline: the icon's alpha grown by the same distance in every direction.
// After a change: /usr/lib/qt6/bin/qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -o outline.frag.qsb outline.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // The rim's width as a share of the texture, per axis.
    vec2 reach;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    float cover = 0.0;
    for (int ring = 1; ring <= 3; ++ring) {
        for (int i = 0; i < 24; ++i) {
            float t = 6.2831853 * float(i) / 24.0;
            vec2 at = qt_TexCoord0 + vec2(cos(t), sin(t)) * reach * (float(ring) / 3.0);
            // The soft drop shadow some icons bring along must not widen the rim.
            cover = max(cover, smoothstep(0.25, 0.85, texture(source, at).a));
        }
    }
    fragColor = vec4(cover) * qt_Opacity;
}
