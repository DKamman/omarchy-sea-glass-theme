#version 300 es
// Sea Glass: the way back up of Hyprland's blur, in place of its own blur2.frag. It
// looks 4 times per pixel instead of 8 and spreads as far, so the blur is as strong.
// The last of these rounds covers every pixel of a window, and is most of the work.
precision highp float;

uniform sampler2D tex;
uniform float     radius;
uniform vec2      halfpixel;

in vec2 v_texcoord;
layout(location = 0) out vec4 fragColor;

void main() {
    vec2 uv = v_texcoord / 2.0, d = halfpixel * radius * 1.1547; // 2 / sqrt(3)
    fragColor = (texture(tex, uv + d) + texture(tex, uv - d) + texture(tex, uv + vec2(d.x, -d.y)) + texture(tex, uv + vec2(-d.x, d.y))) * 0.25;
}
