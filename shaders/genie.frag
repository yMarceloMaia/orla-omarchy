#version 440
layout(location = 0) in vec2 coord;
layout(location = 0) out vec4 color;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float t;
    float edge;
    vec4 box;
    vec4 icon;
};
layout(binding = 1) uniform sampler2D source;
void main() {
    // The last of it dissolves into the icon rather than vanishing.
    color = texture(source, coord) * qt_Opacity * (1.0 - smoothstep(0.9, 1.0, t));
}
