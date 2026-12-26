# Sea Glass for Omarchy

A frosted sea glass look for [Omarchy](https://omarchy.org), with its own dock. This one repo installs and sets up everything: the theme, the shell plugins, the UI font, and later the apps.

> **Status:** first version, not yet run on a real Omarchy machine. The windows, the glass and the title bars did run in Hyprland 0.57.2 in a virtual machine. Make a snapshot with `omarchy snapshot create` before you install.

## Install

Needs Omarchy 4.6.1 or newer (Hyprland 0.57).

```bash
git clone https://github.com/DKamman/omarchy-sea-glass-theme
cd omarchy-sea-glass-theme
./install.sh            # install or update
./install.sh --check    # report what is and isn't in place
./install.sh --titlebar try   # title bars, until you log out
./uninstall.sh          # restore the settings you had
```

## What you get

- **Glass.** The launcher, menus, bar dropdowns, notifications and terminal are frosted and see-through. Apps such as Firefox stay solid. One soft off-white light falls in from the top right. Windows, the launcher and dropdowns cast a soft dark shadow; notifications do not, because Omarchy cuts them off right at the card.
- **Wallpapers.** Sea glass in teal, and a second one in red. Super+Ctrl+Space switches between them.
- **Windows.** 10px macOS-like corners, no gap at the screen edge, 4px between windows.
- **Scrolling layout** as the default. Super+L still gives a single workspace another layout. See below.
- **Title bars**, if you turn them on. One on every window, tiled ones too, with minimize, tile or float, maximize and close. Bar and app are one pane of glass. See below.
- **Bar.** No background, white icons, and a dark gradient behind it.
- **Dock.** A button for all apps, then your pinned apps, then a group per workspace with its open apps. Click a group to go to that workspace and an app to go to its window. The shape under a workspace's number is its layout, as in Omarchy's own switcher: a square tiles, a circle scrolls, a triangle floats. Click it on the workspace you are on for the next layout, the same as Super+L. Right-click an app to pin it, unpin it, or close its window. The pins are the ones from Omarchy's own dock. The dock hides when windows are open; touch the bottom edge to bring it back. A minimized window (Super+M) stays there, dimmed, with the workspace it came from; click it to get it back.
- **Icons.** Our own drawings for the file manager, browser and terminal; other apps keep Omarchy's icons, in this theme's colors. See `icons/`.
- **Lock screen.** Date and a large clock at the top, you and the password field at the bottom, over the sharp wallpaper. A picture in `~/.face` takes the place of your initial. Omarchy's own lock still does the locking and checks the password; ours only draws over it.
- **After unlocking**, the windows of the workspace you were on open again with Omarchy's own opening animation.
- **Inter** for all UI text. The terminal keeps its own font.

## Layout

| Folder | What is in it |
| --- | --- |
| `theme/` | Colors, windows, shell surfaces, terminal, wallpapers |
| `shell/lock/` | What the lock screen looks like; `shell/lock-face` lays it over Omarchy's |
| `shell/` | The light on Omarchy's own cards, lighter small headings, calm hovers, squarer switches, and the hook that keeps them after updates |
| `plugins/` | One folder per shell plugin; the installer picks up every folder with a `manifest.json` |
| `titlebar/` | The Hyprland plugin that draws the title bars. See its README |
| `shaders/` | The glass itself. See its README |
| `apps/` | For later: one folder per app with its own `install.sh` and `uninstall.sh`, run by the main ones |
| `icons/` | The app icons and the script that draws them. See its README |
| `fonts/` | The rule that gives the shell, and only the shell, Inter |
| `design/mockup.html` | Clickable mockup; open it in a browser |
| `design/lock.html` | The same for the lock screen and the unlock animation |
| `design/wallpaper-red.html` | Draws the red wallpaper |
| `tests/` | `node --test tests/*.test.mjs` |

## Layout and keys

| Keys | What they do | In Omarchy |
| --- | --- | --- |
| Super, by itself | The Omarchy menu | Super+Space |
| Super+Space | All apps | Super+Alt+Space, which still works |
| Super+= | Next width: 1/4, 1/3, 1/2, 2/3, 3/4, the whole screen, and round again | 100 pixels at a time |
| Super+- | The same, backwards | 100 pixels at a time |

- The menu opens when you let go of Super, and not if you used another key, a click or the wheel with it.
- The widths work in every layout. In the tiling layout a window next to another can't fill the screen; it then gets as wide as it can.
- A window alone on a workspace keeps its own width, in the middle, as in Niri. To let it always fill the screen, put `hl.config({ scrolling = { fullscreen_on_one_column = true } })` in `~/.config/hypr/looknfeel.lua`. The keys then do nothing for a window that is alone.
- The first install sets aside a default layout you had chosen, and `./uninstall.sh` puts it back. A default you choose afterwards, in Omarchy's menu, stays through updates.
- All of this is in `theme/hyprland.lua`, so another theme has Omarchy's keys and layout again. Your own `~/.config/hypr/bindings.lua` loads later: use `o.rebind` there to change a key.

## The lock screen, and how to get Omarchy's back

Put this in `~/.config/omarchy/shell.toml` to see Omarchy's own lock screen again; it works at once:

```toml
[lock]
face = "omarchy"
```

The installer adds one marked block to `/usr/share/omarchy/shell/plugins/lock/LockView.qml` that loads ours on top. If ours does not load, or another theme is active, or an update of Omarchy changes its lock screen, you see Omarchy's own and can unlock as always. If the shell itself crashes while locked, Hyprland keeps the screen shut. Omarchy's way back in is then `omarchy restart shell` from a TTY (Ctrl+Alt+F3), which locks again with a password field.

## Title bars, and what to do if they go wrong

They are drawn by a plugin that runs inside Hyprland. A fault in it takes your whole session along, so the installer leaves them off until you ask:

```bash
./install.sh --titlebar try   # build and load, only until you log out
./install.sh --titlebar on    # keep them
./install.sh --titlebar off   # back to Omarchy's own, on floating windows only
```

- **After `try`** a new login is always without them.
- **After `on`** they stay off by themselves if Hyprland stops within 10 seconds of loading them.
- **By hand**, also from a TTY (Ctrl+Alt+F3): `rm ~/.config/sea-glass/titlebar`, then log in again.
- **After a Hyprland update** they have to be built again: log out and in, then `./install.sh`. Until then you have Omarchy's own.
- Super+F, the full screen without bars, has no title bar either. The button in the bar fills the workspace and keeps it.

To leave an app without one, put this in `~/.config/hypr/hyprland.lua`, at the end:

```lua
if hl.plugin.seaglassbar then
  hl.window_rule({ match = { class = "^firefox$" }, ["seaglassbar:no_bar"] = true })
end
```

## Known limits

- Hyprland opens a window with its animation only when the window is new. After unlocking, `plugins/seaglass.unlock` therefore shows a still of each window opening over the wallpaper, and then makes way for the real windows. The bar appears at the end. Windows that may not be captured, such as password managers, may show black or appear only at the end. With animations off, on a video wallpaper, or if you unlock within about a second, there is no animation.

- The glass is our own shader, loaded in place of one of Hyprland's. That way in is not documented, so an update of Hyprland can break it. `./install.sh --glass frost` goes back to Hyprland's own frosted glass, and `--glass own` returns to ours. To try other values, see `[glass]` in `theme/shell.toml`.
- The launcher, menus, notifications and dropdowns are Omarchy's. For the light on them, the installer adds a small marked block to `/usr/share/omarchy/shell/Ui/BorderSurface.qml`. That needs `sudo`. A pacman hook adds it again after an update, other themes don't show it, and `./uninstall.sh` takes it out. If a future Omarchy draws its cards differently, the block is skipped and only the light is missing.
- Omarchy fixes the grey of small headings, the fill of hovered buttons, the corners of buttons and the pill shape of switches and sliders in the code, and shows the launcher and app grid without an animation. The installer makes them settings, `[glass] soft-text`, `hover-fill`, `button-radius`, `control-radius` and `open-animation` in `shell.toml`, by editing those lines under `/usr/share/omarchy/shell`. Themes without the setting look as before, and the same hook and `./uninstall.sh` handle it.
- The volume and brightness popup stays nearly solid: Omarchy fixes its opacity.
- With no gap at the screen edge, the bar dropdowns also sit against the bar and the edge.
