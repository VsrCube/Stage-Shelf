#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 extent;
    float corner;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 uv = qt_TexCoord0;
    // Integrate the projected pixel footprint before enhancing fine edges.
    // Derivatives include both the live yaw and fractional display scale.
    vec2 x = dFdx(uv);
    vec2 y = dFdy(uv);
    vec2 u = x * .35, v = y * .35;
    vec4 center = (texture(source, uv) + texture(source, uv + u) + texture(source, uv - u)
                 + texture(source, uv + v) + texture(source, uv - v)
                 + texture(source, uv + u + v) + texture(source, uv - u - v)
                 + texture(source, uv + u - v) + texture(source, uv - u + v)) / 9.0;
    vec3 surrounding = (texture(source, uv + x).rgb + texture(source, uv - x).rgb
                      + texture(source, uv + y).rgb + texture(source, uv - y).rgb) * .25;
    // Limit overshoot near high-contrast text and preserve the original hue.
    float edge = dot(center.rgb - surrounding, vec3(.2126, .7152, .0722));
    // Preserve small type without a sharpening halo along bright bars.
    float gain = mix(.72,.12,smoothstep(.095,.24,abs(edge)));
    center.rgb = clamp(center.rgb + clamp(edge*gain,-.075,.075),vec3(0),vec3(center.a));
    // Match the frame distance exactly. Fade through the inner rim instead
    // of cutting the image off at the boundary of a second inset rectangle.
    vec2 q = abs((uv-.5)*extent) - extent*.5 + corner;
    float sd = length(max(q,vec2(0))) + min(max(q.x,q.y),0.0) - corner;
    float px = max(length(vec2(dFdx(sd), dFdy(sd))), .001);
    fragColor = center * (1.0 - smoothstep(-1.0-.85*px,-1.0+.85*px,sd)) * qt_Opacity;
}
