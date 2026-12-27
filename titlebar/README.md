# Title bars

A Hyprland plugin that puts a bar on every window and makes bar and app one pane of glass. `./install.sh` builds and loads it; the settings, colors and buttons are in `theme/hyprland.lua`. It has run in Hyprland 0.57.2 in a virtual machine, on one screen at scale 1.

It starts from [omarchy-hyprland-titlebars](https://github.com/omacom/omarchy-hyprland-titlebars) (commit a8a19d7), which Omarchy 4.6.3 uses for its own bars. That one is a fork of [hyprbars](https://github.com/hyprwm/hyprland-plugins/tree/main/hyprbars). Their licenses are in `LICENSE` (BSD, hyprbars) and `LICENSE.MIT` (Omarchy).

What is different:

- **Every window**, not only floating ones. The tile button works both ways and its icon says which.
- **One pane** (`glass.cpp`). Hyprland blurs behind an app's own surface only. Here one pane is drawn under both, and the app goes over it without a blur of its own and with square top corners. The border and shadow go around the whole.
- **Buttons run Lua inside Hyprland** instead of starting `hyprctl`.
- A window that comes loose from the tiles keeps its bar on the screen.
- Its own names (`plugin.seaglassbar`, `seaglassbar:no_bar`), so it can be loaded next to Omarchy's, which the theme then turns off.
- Bar images, text plates and the option to follow an app's own frame are left out.

Hyprland has no stable interface for plugins: it has to be built for the exact version that runs, and an update can break the build. `glass.cpp` reads a private list of Hyprland's (`CRenderPass::m_passElements`), so look there first.
