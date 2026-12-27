#version 300 es
#define ALLOW_INCLUDES
#extension GL_ARB_shading_language_include : enable
// Sea Glass, the frosted body. Takes the place of Hyprland's "acrylic" blur,
// because that one is told the shape of the window it is drawn for. What is behind
// the glass is already blurred here.
//
// A window is a slab with a thickness, and what you see follows from that: Snell
// for the shift, Fresnel for the reflection, Beer-Lambert for the color. The
// shell's panels are flat glass, because Hyprland does not know their shape.
precision highp float;

in vec2           v_texcoord;
uniform sampler2D tex;

uniform int   acrylicEnabled;
uniform vec4  acrylicExtent;
uniform float acrylicRadius;
uniform float noise;
uniform float brightness;

#include "defines.h"
#if USE_CM
uniform int sourceTF;
uniform int targetTF;
#include "CM.glsl"
#endif
#include "blurFinish.glsl"

//@relief
//@light
//@slab
#ifndef SG_UP
#define SG_UP 1.0             // -1 where gl_FragCoord counts down from the top
#endif
#ifndef SG_THICK
#define SG_THICK 6.0          // thickness of a window's glass: 4 to 48
#endif
#ifndef SG_DEPTH
#define SG_DEPTH 1.5          // saturation behind a panel
#endif
#ifndef SG_WINDOW_LIGHT
#define SG_WINDOW_LIGHT 0.53  // strength of the light on the terminal
#endif
// Never read further than this, in screen pixels. Hyprland blurs only so much around
// a change; beyond that lies old or empty picture. See blur.acrylic in hyprland.lua.
#define SG_FARTHEST 47.0

layout(location = 0) out vec4 fragColor;

// What is behind is already blurred over some 30 pixels, so one look at it is enough:
// scattering a ray over a few pixels more cannot be seen, and costs a lot on a large
// screen. at is in screen pixels, y up. dx and dy are one pixel in the picture.
vec4 behind(vec2 at, vec2 dx, vec2 dy) {
    return texture(tex, clamp(v_texcoord + at.x * dx + at.y * SG_UP * dy, vec2(0.0), vec2(1.0)));
}

// Glass with a rim: a window, its bar included.
vec4 slab(vec2 p, vec2 half_, vec2 dx, vec2 dy) {
    float thick  = clamp(SG_THICK, 4.0, 48.0);
    vec2  px     = (p + half_) / SG_SCALE;
    vec3  relief = sgRelief(px);
    p.y         *= SG_UP;
    float light  = sgLight(p, half_, relief);

    // By far the most of a window is its flat middle. There is no lens there, no glow
    // and no shade, so it skips all of that.
    float focus = 0.0, shade = 0.0, path = thick * (0.92 + 0.16 * relief.x);
    vec4  color, beside;
    vec2  inside = half_ - abs(p);
    if (min(inside.x, inside.y) > (thick * 1.9 + 3.0) * SG_SCALE) {
        // Only the swells tilt the top; for so slight a tilt Snell comes down to this.
        vec2 at = relief.yz * (0.10 + thick * 0.004) * (1.0 - 1.0 / SG_INDEX) * (path + 4.0 + thick * 0.7) * SG_SCALE;
        color   = texture(tex, v_texcoord + at.x * dx + at.y * dy);
        beside  = vec4(color.rgb, 0.043);
    } else {
        Slab s = sgSlab(p, half_, relief * vec3(1.0, 1.0, SG_UP), thick);
        focus  = sgFocus(s, p, half_, relief, thick);
        shade  = sgShade(s, focus, light);
        path   = s.path;
        // Keep the bend inside what may be read, without a visible line where it stops.
        vec2 shift = s.shift * SG_SCALE;
        shift /= sqrt(1.0 + dot(shift, shift) / (SG_FARTHEST * SG_FARTHEST));
        color  = behind(shift, dx, dy);
        // The rim mirrors what lies next to the window, and a bit of it seeps in.
        beside = vec4(behind(s.out_ * SG_FARTHEST, dx, dy).rgb, clamp(s.mirror + s.rim * s.rim * s.rim * 0.22, 0.0, 0.6));
    }

    // Beer-Lambert: light fades with exp(-distance). The glass itself has no color,
    // so the color that is strongest behind it is the one that gets through best.
    float most  = max(max(color.r, color.g), max(color.b, 0.001));
    vec3  takes = (1.0 - color.rgb / most) * 0.030 + 0.0035;
    color.rgb  *= exp(-takes * path * SG_ABSORB);
    float grey  = dot(color.rgb, vec3(0.2126, 0.7152, 0.0722));
    color.rgb   = clamp(mix(vec3(grey), color.rgb, 1.3), 0.0, 1.0);
    // A white page behind the glass is held back.
    color.rgb  *= mix(1.0, 0.66, smoothstep(0.3, 1.0, grey));
    color.rgb  *= 1.0 + dot(relief.yz, SG_LIGHT) * 0.05;
    color.rgb   = mix(color.rgb * (1.0 - shade * 0.62), beside.rgb, beside.a);

    // Light that went through the glass has the color of the glass: brighter and
    // more saturated rather than white.
    vec3 through = color.rgb / max(max(max(color.r, color.g), color.b), 0.05);
    vec3 lit     = focus * mix(SG_WHITE, through, 0.65) * 0.95 + SG_WHITE * light;
    // Fades out towards white, or it would end in a flat spot over a light page.
    color.rgb    = color.a - (color.a - color.rgb) * exp(-lit * SG_WINDOW_LIGHT * 1.7);
    color.rgb   += sgGrain(px) * 0.05 * color.a;
    return color;
}

// Flat glass, for a panel of the shell. Its light is drawn by card.frag.
vec4 flatGlass(vec2 dx, vec2 dy) {
    vec2  px     = gl_FragCoord.xy / SG_SCALE;
    vec3  relief = sgRelief(px);
    vec2  at     = relief.yz * 30.0 * SG_SCALE;
    vec4  color  = texture(tex, clamp(v_texcoord + at.x * dx + at.y * dy, vec2(0.0), vec2(1.0)));
    // Slopes that face the light pass more of it on.
    color.rgb *= 1.0 + dot(relief.yz, SG_LIGHT) * 0.05;
    // Thick glass keeps the color of what is behind it, instead of going milky.
    float grey = dot(color.rgb, vec3(0.2126, 0.7152, 0.0722));
    color.rgb  = clamp(mix(vec3(grey), color.rgb, SG_DEPTH), 0.0, 1.0);
    // A white page behind the glass is held back, so text stays readable while
    // the glass can be clear enough to show darker colors in full.
    color.rgb *= mix(1.0, 0.66, smoothstep(0.3, 1.0, grey));
    color.rgb += sgGrain(px) * 0.05 * color.a;
    return color;
}

void main() {
    vec2 half_ = acrylicExtent.zw * 0.5, dx = dFdx(v_texcoord), dy = dFdy(v_texcoord);
    // A panel lies on a layer larger than itself. Hyprland passes the box of that
    // layer; it has no rounding, which is how to tell it from a window.
    vec4 color = acrylicEnabled != 0 && acrylicRadius > 0.5 ? slab(gl_FragCoord.xy - acrylicExtent.xy - half_, half_, dx, dy) : flatGlass(dx, dy);
    fragColor = blurFinish(clamp(color, 0.0, 1.0), v_texcoord, noise, brightness
#if USE_CM
                           ,
                           sourceTF, targetTF, convertMatrix, srcTFRange, dstTFRange
#endif
    );
}
