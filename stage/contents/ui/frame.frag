#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 extent;
    float padding;
    float corner;
    vec4 base;
    float rim;
};

void main() {
    // Keep both sides of the outline inside the mesh, even on a tilted edge.
    vec2 q = abs((qt_TexCoord0-.5)*(extent+2.0*padding)) - extent*.5 + corner;
    float d = length(max(q,vec2(0))) + min(max(q.x,q.y),0.0) - corner;
    float px = max(length(vec2(dFdx(d), dFdy(d))), .001);
    float body = 1.0 - smoothstep(-.87*px, .87*px, d);
    float line = smoothstep(-1.0-.8*px, -1.0+.8*px, d);
    float shadow = .32 * (1.0-smoothstep(-.55,padding,d));
    vec3 color = mix(base.rgb,vec3(.88,.92,.98),line*rim);
    // Premultiplied coverage. The outside fades away without a second hard edge.
    vec4 shade = vec4(vec3(.025,.034,.055)*shadow,shadow);
    fragColor = mix(shade,vec4(color,1.0),body)*qt_Opacity;
}
