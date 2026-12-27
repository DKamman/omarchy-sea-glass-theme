# Sea glass shaders

`install.sh` puts these files in place and `design/mockup.html` runs them. The glass of windows has run in Hyprland 0.57.2, in a virtual machine without a graphics card; the panels have not.

| File | For | Does |
| --- | --- | --- |
| `acrylicfinish.frag` | Hyprland, in place of the `acrylic` blur variant | A window is a slab with a thickness (`slab.glsl`, see below), its title bar included. The shell's panels are flat glass: the blurred background through an uneven surface |
| `blur2.frag` | Hyprland, in place of its own | The way back up of the blur, with 4 looks per pixel instead of 8 and the same spread |
| `card.frag` with `light.glsl` | A Qt effect on the launcher, dropdowns and dock | The same light on a card: off-white, from the top right |
| `relief.glsl` | Both | The surface: calm swells and a very fine grain |

`build` pastes `relief.glsl`, `light.glsl` and `slab.glsl` in at the `//@relief`, `//@light` and `//@slab` lines. After changing `card.frag`, `light.glsl` or `relief.glsl`, run `shaders/build card` and commit `shell/card.frag.qsb`.

- Hyprland 0.57.2 looks for `~/.config/hypr/shaders/<name>` before it uses its built-in shader of that name. The file compiles together with the include files from that package.
- Hyprland tells the shader the shape of a window, but not of a card inside a shell panel. That is why a card's light has to be drawn in Qt, which does know it, and why only the terminal bends the background along its rim.
- The line of light around windows and cards needs no shader: it is a border gradient.
- Hyprland counts `gl_FragCoord.y` from the top, so `build` sets `SG_UP` to -1. Checked: the light comes from the top.
- The shader gets one scale, that of the sharpest monitor. Run `install.sh` again after changing a monitor's scale.
- Overriding built-in shaders is not a documented Hyprland feature. An update can change what the file must look like, so check it after every Hyprland update.

## The slab

What a window looks like follows from its glass having a thickness. The design calls this version 2; version 1 was a flat blur with a bend along the rim.

| What you see | Where it comes from |
| --- | --- |
| The rim shifts what is behind it, more on thicker glass | Snell's law, index 1.52, through a convex rim (`refract` in `sgSlab`) |
| The rim mirrors what lies next to the window | Fresnel, in Schlick's approximation, plus some extra (ours, not physics) |
| Thick glass is darker and keeps color better | Beer-Lambert: `exp(-distance)`. The glass has no color, so it follows the background (ours: real glass has a fixed color) |
| Matte | Scatter by a rough surface: Hyprland's blur |
| A glow in the bottom left corner, in the color of what is behind | Light from the top right that gathers where the far rim turns it to the eye. A painted shape, not traced light |
| Darker rim on the other sides | The same rim bending light away from the eye |

### What Hyprland 0.57.2 allows

- **Can:** all of it on windows that are see-through themselves, such as the terminal. The shader gets the window's place, size and corners, and the picture of the whole monitor.
- **Thickness:** `[glass] thickness` in `theme/shell.toml`, 4 to 48, after `./install.sh`. 6 (thin) is the default; the mockup calls 18 medium and 40 thick. One value for all windows.
- **Reach:** at most 47 screen pixels around a point, or old picture shows up when only part of the screen is redrawn. That is 47 pixels at scale 1, but 24 at scale 2, so the lens is weaker there. `SG_FARTHEST` keeps to it.
- **Neighbors:** the shader sees only what is drawn before the window. The color of a window that is drawn later does not reach it.
- **Cannot:** a lens in the launcher, dropdowns and dock. Hyprland passes the box of the layer they lie on, not of the card. `sgCard2` gives them light and shade in Qt, which cannot see the background. A lens there needs a Hyprland plugin of our own.

### What it costs

Hyprland blurs again behind a see-through window whenever something in it changes, because the `acrylic` variant is always live: it cannot reuse a blurred wallpaper. So every pixel counts, most of all in the last round of the blur and in our shader, which cover the whole window.

- The flat middle of a window skips the lens, the glow and the shade.
- One look at the background per pixel, not five: it is already blurred over some 30 pixels, and four looks a few pixels apart could not be told from one.
- `blur2.frag` halves the most expensive part of the blur.
- `blur.acrylic.refraction = 0` in `theme/hyprland.lua` makes Hyprland redraw less around a change.

Measured with Hyprland's own blur shaders on a processor, not on a graphics card: about 40% less time per frame, and no pixel more than 2 steps out of 255 different.
