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
// Hyprland redraws no more than this around a change behind the glass, in screen
// pixels. Reading further shows old or empty picture.
#define SG_FARTHEST 47.0

layout(location = 0) out vec4 fragColor;

// at is in screen pixels, y up.
vec4 behind(vec2 at) {
    at *= min(1.0, SG_FARTHEST / max(length(at), 0.001));
    at.y *= SG_UP;
    return texture(tex, clamp(v_texcoord + at.x * dFdx(v_texcoord) + at.y * dFdy(v_texcoord), vec2(0.0), vec2(1.0)));
}

// Glass with a rim: a window, its bar included.
vec4 slab(vec2 p, vec2 half_) {
    float thick  = clamp(SG_THICK, 4.0, 48.0);
    vec2  px     = (p + half_) / SG_SCALE;
    vec3  relief = sgRelief(px);
    p.y         *= SG_UP;
    Slab  s      = sgSlab(p, half_, relief * vec3(1.0, 1.0, SG_UP), thick);
    float light  = sgLight(p, half_, relief);
    float focus  = sgFocus(s, p, half_, relief, thick);
    float shade  = sgShade(s, focus, light);

    // The matte skin scatters the ray; the further it still has to go, the wider.
    float turn = sgHash(gl_FragCoord.xy) * 6.2832, spread = (1.5 + thick * 0.12) * (0.5 + relief.x) * min(SG_UNEVEN, 1.0);
    // Keep the bend inside what may be read, without a visible line where it stops.
    vec2  shift = s.shift * SG_SCALE;
    float room  = SG_FARTHEST - spread * SG_SCALE;
    shift      /= sqrt(1.0 + dot(shift, shift) / (room * room));
    vec4  color = vec4(0.0);
    for (int i = 0; i < 4; ++i) {
        color += behind(shift + vec2(cos(turn), sin(turn)) * spread * SG_SCALE) * 0.25;
        turn  += 1.5708;
    }

    // Beer-Lambert: light fades with exp(-distance). The glass itself has no color,
    // so the color that is strongest behind it is the one that gets through best.
    float most  = max(max(color.r, color.g), max(color.b, 0.001));
    vec3  takes = (1.0 - color.rgb / most) * 0.030 + 0.0035;
    color.rgb  *= exp(-takes * s.path * SG_ABSORB);
    float grey  = dot(color.rgb, vec3(0.2126, 0.7152, 0.0722));
    color.rgb   = clamp(mix(vec3(grey), color.rgb, 1.3), 0.0, 1.0);
    // A white page behind the glass is held back.
    color.rgb  *= mix(1.0, 0.66, smoothstep(0.3, 1.0, grey));
    color.rgb  *= 1.0 + dot(relief.yz, SG_LIGHT) * 0.05;

    // The rim mirrors what lies next to the window, and a bit of it seeps in.
    vec3 beside = behind(s.out_ * SG_FARTHEST).rgb;
    color.rgb   = mix(color.rgb * (1.0 - shade * 0.62), beside, clamp(s.mirror + s.rim * s.rim * s.rim * 0.22, 0.0, 0.6));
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
vec4 flatGlass() {
    vec2  px     = gl_FragCoord.xy / SG_SCALE;
    vec3  relief = sgRelief(px);
    // Sand-blasted skin: every point scatters a little, more in the rough patches.
    float turn   = sgHash(gl_FragCoord.xy) * 6.2832, spread = mix(1.5, 7.0, smoothstep(0.35, 0.65, relief.x)) * min(SG_UNEVEN, 1.0);
    vec4  color  = vec4(0.0);
    for (int i = 0; i < 4; ++i) {
        vec2 at = (relief.yz * 30.0 + vec2(cos(turn), sin(turn)) * spread) * SG_SCALE;
        color  += texture(tex, clamp(v_texcoord + at.x * dFdx(v_texcoord) + at.y * dFdy(v_texcoord), vec2(0.0), vec2(1.0))) * 0.25;
        turn   += 1.5708;
    }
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
    vec2 half_ = acrylicExtent.zw * 0.5;
    // A panel lies on a layer larger than itself. Hyprland passes the box of that
    // layer; it has no rounding, which is how to tell it from a window.
    vec4 color = acrylicEnabled != 0 && acrylicRadius > 0.5 ? slab(gl_FragCoord.xy - acrylicExtent.xy - half_, half_) : flatGlass();
    fragColor = blurFinish(clamp(color, 0.0, 1.0), v_texcoord, noise, brightness
#if USE_CM
                           ,
                           sourceTF, targetTF, convertMatrix, srcTFRange, dstTFRange
#endif
    );
}
