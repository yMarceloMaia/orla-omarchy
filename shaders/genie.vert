#version 440
// Pours a window into its dock icon. The far end of the window follows the near one, and what passes between them
// narrows along a curve from the window's sides to the icon's.
layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 coord;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float t;      // 0 is the window in its place, 1 is all of it in the icon
    float edge;   // the dock's side: 0 bottom, 1 top, 2 left, 3 right
    vec4 box;     // the window: x, y, width, height
    vec4 icon;
};
void main() {
    coord = qt_MultiTexCoord0;
    bool side = edge > 1.5;
    bool backwards = edge > 0.5 && edge < 2.5;
    // `down` runs from the end of the window away from the dock to the one beside it; `across` along the dock.
    float down = side ? coord.x : coord.y;
    float across = side ? coord.y : coord.x;
    if (backwards) down = 1.0 - down;
    vec2 windowAlong = side ? box.xz : box.yw;
    vec2 windowAcross = side ? box.yw : box.xz;
    vec2 iconAlong = side ? icon.xz : icon.yw;
    vec2 iconAcross = side ? icon.yw : icon.xz;
    float far = backwards ? windowAlong.x + windowAlong.y : windowAlong.x;
    float near = backwards ? windowAlong.x : windowAlong.x + windowAlong.y;
    float mouth = iconAlong.x + iconAlong.y * 0.5;

    float reach = smoothstep(0.0, 0.5, t);
    float follow = smoothstep(0.22, 1.0, t);
    float along = mix(mix(far, mouth, follow), mix(near, mouth, reach), down);
    float fraction = clamp((along - far) / (abs(mouth - far) < 1.0 ? 1.0 : mouth - far), 0.0, 1.0);
    float pinch = fraction * fraction * (3.0 - 2.0 * fraction) * reach;
    float start = mix(windowAcross.x, iconAcross.x, pinch);
    float size = mix(windowAcross.y, iconAcross.y, pinch);
    float place = start + across * size;
    gl_Position = qt_Matrix * vec4(side ? vec2(along, place) : vec2(place, along), 0.0, 1.0);
}
