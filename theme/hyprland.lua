-- Sea Glass: needs Hyprland 0.57 (Omarchy 4.6.1) for its blur variants.

-- Our own glass shader, or Hyprland's frost. ./install.sh --glass sets this: the
-- shader takes the place of the "acrylic" variant, so it has to be in place.
local own_glass = true

-- The light falls in at the top right, and so the rim is brightest there.
local rim = { colors = { "rgba(fff6e86b)", "rgba(fff6e821)", "rgba(ffffff12)" }, angle = 135 }
local rim_inactive = { colors = { "rgba(fff6e840)", "rgba(fff6e817)", "rgba(ffffff0d)" }, angle = 135 }

local blur = {
  enabled = true,
  noise = 0.03,
  brightness = 0.85,
  popups = true,
}
if own_glass then
  blur.variant = "acrylic"
  blur.size = 6
  blur.passes = 4
  blur.vibrancy = 0.5
  -- Our shader has its own bend. Hyprland redraws refraction pixels more around every
  -- change, 2.5 times over, so each letter typed costs more. It already takes 180 for
  -- this blur, which spreads 120; the 47 our shader reads around a pixel fit in there.
  blur.acrylic = { refraction = 0, clarity = 0 }
else
  blur.variant = "frost"
  blur.size = 8
  blur.passes = 3
  blur.vibrancy = 0.35
  -- Fine grain without visible waves, like tumbled glass.
  blur.glass = { refraction = 5.0, size = 8.0, roughness = 0.25 }
end

hl.config({
  general = {
    gaps_out = 0,
    gaps_in = 2, -- counted per window, so 4px between two windows
    border_size = 1,
    -- For every workspace without a layout of its own. Super + L still sets those,
    -- and so does a default chosen in Omarchy's menu: both load after this.
    layout = "scrolling",
    col = {
      active_border = rim,
      inactive_border = rim_inactive,
    },
  },
  scrolling = {
    column_width = 0.5,
    -- With this on, a window alone on a workspace fills the screen whatever its width,
    -- and Super + = does nothing there. seaglass.fit gives it the full width instead.
    fullscreen_on_one_column = false,
  },
  group = {
    col = {
      border_active = rim,
      border_inactive = rim_inactive,
    },
  },
  decoration = {
    -- macOS window corners: a 10px radius that eases into the straight edge.
    rounding = 10,
    rounding_power = 2.6,
    -- App content stays solid; only surfaces that are see-through themselves
    -- (the terminal, the shell's panels) show the frost.
    active_opacity = 1.0,
    inactive_opacity = 1.0,
    -- With frost, a white inset glow gives the glass its thickness.
    glow = {
      enabled = not own_glass,
      range = 14,
      render_power = 3,
      color = "rgba(ffffff38)",
      color_inactive = "rgba(ffffff1f)",
    },
    -- Soft and dark. Hyprland leaves it out under the window itself, so it does not
    -- darken the glass. Tiled windows have 4px between them, so there it falls over
    -- the neighbours, most of all from the focused window, which is drawn last.
    shadow = {
      enabled = true,
      range = 36,
      render_power = 3,
      offset = "0 8",
      color = "rgba(00000047)",
      color_inactive = "rgba(00000026)",
    },
    blur = blur,
  },
})

-- Frost behind the shell. ignore_alpha sits above the shadow (0.28) and below the
-- panels (0.46), so only the panels themselves are frosted. Where a dim layer (0.25)
-- lies under both, together they come to 0.46 and 0.6.
hl.layer_rule({
  name = "seaglass-shell",
  match = { namespace = "^omarchy-(bar|keyboard-panel|notifications|osd|network-qr|image-selector)$" },
  blur = true,
  blur_popups = true,
  ignore_alpha = 0.4,
})
hl.layer_rule({
  name = "seaglass-shell-dimmed",
  match = { namespace = "^omarchy-(menu|dock-apps|clipboard|emojis|polkit|reminders)$" },
  blur = true,
  blur_popups = true,
  ignore_alpha = 0.52,
})
hl.layer_rule({
  name = "seaglass-dock",
  match = { namespace = "^seaglass-dock$" },
  blur = true,
  ignore_alpha = 0.2,
})

-- The wallpaper that windows open on after unlocking; the plugin fades it itself.
hl.layer_rule({
  name = "seaglass-unlock",
  match = { namespace = "^seaglass-unlock$" },
  no_anim = true,
})

-- Omarchy turns every compositor animation off for these. A fade lets them close like
-- the dropdowns do; the opening is in shell/soft-text.
hl.layer_rule({
  name = "seaglass-close",
  match = { namespace = "^omarchy-(menu|dock-apps|clipboard|emojis|reminders)$" },
  no_anim = false,
  animation = "fade",
})

hl.curve("seaglassSlide", { type = "bezier", points = { { 0.25, 0.9 }, { 0.3, 1 } } })
hl.animation({ leaf = "workspaces", enabled = true, speed = 6, bezier = "seaglassSlide", style = "slide" })

-- Inter on the launcher, menus, clipboard and password prompt.
hl.env("OMARCHY_MENU_FONT", "Inter")

-- Minimizing is Omarchy's own way: the window waits on special:minimized, with the
-- workspace it came from as a tag. Omarchy's command does nothing while its dock is
-- off, and here it is: our dock shows the window, dimmed, and a click brings it back.
seaglass = {}
function seaglass.minimize(address)
  local window = address and hl.get_window("address:" .. address) or hl.get_active_window()
  local from = window and window.workspace and window.workspace.id
  if not from or from < 1 then
    return
  end
  for _, tag in ipairs(window.tags or {}) do
    if tag:match("^omarchy%-minimized%-from%-") then
      hl.dispatch(hl.dsp.window.tag({ tag = "-" .. tag, window = window }))
    end
  end
  hl.dispatch(hl.dsp.window.tag({ tag = "+omarchy-minimized-from-" .. math.floor(from), window = window }))
  hl.dispatch(hl.dsp.window.move({ workspace = "special:minimized", follow = false, window = window }))
end
hl.unbind("SUPER + M")
hl.bind("SUPER + M", function() seaglass.minimize() end, { description = "Minimize window to the dock" })

-- Super + = and Super + - step a window through fixed parts of the screen's width,
-- and go round at the end, in place of Omarchy's 100 pixels at a time.
local WIDTHS = { 1 / 4, 1 / 3, 1 / 2, 2 / 3, 3 / 4, 1 }

local function next_width(now, step)
  -- The margin takes a width with the gaps off it, or Omarchy's 0.49, as the step it is.
  for i = step > 0 and 1 or #WIDTHS, step > 0 and #WIDTHS or 1, step do
    if (WIDTHS[i] - now) * step > 0.02 then
      return WIDTHS[i]
    end
  end
  return step > 0 and WIDTHS[1] or WIDTHS[#WIDTHS]
end

-- Where a monitor has room for windows, in the layout's own pixels.
local function room(monitor)
  local width = (monitor.transform or 0) % 2 == 1 and monitor.height or monitor.width
  local reserved = monitor.reserved or {}
  local left, right = reserved.left or 0, reserved.right or 0
  return monitor.x + left, width / monitor.scale - left - right
end

-- For windows that are not columns. Returns whether the window got closer to the width.
local function set_width(window, width)
  local before = window.size.x
  local function widen(by)
    hl.dispatch(hl.dsp.window.resize({ x = math.floor(by + 0.5), y = 0, relative = true, window = window }))
  end
  -- In a split, "wider" moves the divider to the right, which makes the window on
  -- that side of it narrower. Then it has to go the other way.
  for _, way in ipairs({ 1, -1 }) do
    local by = (width - window.size.x) * way
    widen(by)
    if math.abs(width - window.size.x) < math.abs(width - before) - 1 then
      return true
    end
    widen(-by)
  end
  return false
end

-- A window that is alone on a scrolling workspace gets the full width, until Super + =
-- gives it another one or a second window joins it. A tag holds the width to go back to
-- then, in thousandths, or "kept" once a key has set it. Tags survive a reload.
local ALONE = "seaglass-alone-"

local function alone_tag(window)
  for _, tag in ipairs(window.tags or {}) do
    if tag:sub(1, #ALONE) == ALONE then
      return (tag:sub(#ALONE + 1):gsub("%*$", ""))
    end
  end
end

local function set_alone_tag(window, value)
  local old = alone_tag(window)
  if old == value then
    return
  end
  if old then
    hl.dispatch(hl.dsp.window.tag({ tag = "-" .. ALONE .. old, window = window }))
  end
  if value then
    hl.dispatch(hl.dsp.window.tag({ tag = "+" .. ALONE .. value, window = window }))
  end
end

function seaglass.keep_width(window)
  if alone_tag(window) then
    set_alone_tag(window, "kept")
  end
end

local function colresize(width)
  hl.dispatch(hl.dsp.layout(string.format("colresize %.5f", width)))
end

-- "colresize" only reaches the focused window. Resizing reaches any, but there Hyprland
-- stops a column at the edge of the screen: one in the middle comes halfway each time.
local function set_column(window, width)
  if window.active then
    colresize(width)
    return
  end
  local _, screen = room(window.monitor)
  for _ = 1, 20 do
    local layout = window.layout
    local by = layout and layout.column and (width - layout.column.width) * screen or 0
    if math.abs(by) < 0.01 then
      return
    end
    hl.dispatch(hl.dsp.window.resize({ x = by, y = 0, relative = true, window = window }))
  end
end

-- After a column got narrower the view stays where it was, past empty space or half a
-- window. It comes back when everything fits for a moment, and then follows the focus.
-- Only the workspace with the focus can be put right, so the others wait in "stale".
local stale = {}
local function look_again()
  local window = hl.get_active_window()
  local column = window and window.layout and window.layout.column
  if column and stale[window.workspace.name] then
    stale[window.workspace.name] = nil
    local width = column.width
    colresize(0.05)
    colresize(width)
  end
end

function seaglass.fit()
  local workspaces = {}
  for _, window in ipairs(hl.get_windows()) do
    local column = window.layout and window.layout.name == "scrolling" and window.layout.column
    local workspace = window.workspace
    if column and window.monitor and workspace and workspace.name ~= "special:minimized" then
      local here = workspaces[workspace.name] or { columns = 0, first = {} }
      workspaces[workspace.name] = here
      if not here.first[column.index] then
        here.first[column.index] = window
        here.columns = here.columns + 1
      end
      here.busy = here.busy or (window.fullscreen or 0) ~= 0
    elseif not column and alone_tag(window) == "kept" then
      -- Floating, or in another layout: back here it starts at the full width again.
      set_alone_tag(window, nil)
    end
  end
  for name, here in pairs(workspaces) do
    for _, window in pairs(here.busy and {} or here.first) do
      local tag = alone_tag(window)
      if here.columns > 1 then
        set_alone_tag(window, nil)
        if tonumber(tag) then
          set_column(window, tonumber(tag) / 1000)
          stale[name] = true
        end
      elseif tag ~= "kept" then
        if not tag then
          set_alone_tag(window, string.format("%d", math.floor(window.layout.column.width * 1000 + 0.5)))
        end
        set_column(window, 1)
      end
    end
  end
  look_again()
end

-- Most of these come before the window is in or out of the layout.
local function fit_soon()
  hl.timer(seaglass.fit, { type = "oneshot", timeout = 1 })
end
hl.on("window.open", seaglass.fit)
for _, event in ipairs({ "window.close", "window.destroy", "window.fullscreen", "window.update_state", "config.reloaded" }) do
  hl.on(event, fit_soon)
end
hl.on("window.move_to_workspace", function(window)
  if alone_tag(window) == "kept" then
    set_alone_tag(window, nil)
  end
  fit_soon()
end)
hl.on("window.active", function()
  if next(stale) then
    fit_soon()
  end
end)

function seaglass.step_width(step)
  return function()
    local window = hl.get_active_window()
    if not window or not window.monitor or (window.fullscreen or 0) ~= 0 then
      return
    end
    local column = window.layout and window.layout.name == "scrolling" and window.layout.column
    if column then
      seaglass.keep_width(window)
      colresize(next_width(column.width, step))
      return
    end

    local left, width = room(window.monitor)
    local wanted = next_width(window.size.x / width, step)
    -- A split can't always give that much. Then go round, as after the last step.
    if not set_width(window, wanted * width) and not window.floating then
      set_width(window, (step > 0 and WIDTHS[1] or WIDTHS[#WIDTHS]) * width)
    end
    if window.floating then
      local x = math.max(left, math.min(window.at.x, left + width - window.size.x))
      hl.dispatch(hl.dsp.window.move({ x = math.floor(x - window.at.x), y = 0, relative = true, window = window }))
    end
  end
end

-- code:21 and code:20 are the = and - keys, as Omarchy names them.
for _, bind in ipairs({ { "SUPER + code:21", "Next window width", 1 }, { "SUPER + code:20", "Previous window width", -1 } }) do
  local action = seaglass.step_width(bind[3])
  -- So that the keybindings menu can run it as well.
  o.bind_expressions[action] = "seaglass.step_width(" .. bind[3] .. ")"
  o.rebind(bind[1], bind[2], action)
end

-- Super by itself opens the Omarchy menu, on release, and only when no other key was
-- used with it. The command and not { menu = "root" }: that sends the shell a shortcut
-- that it only acts on when a key goes down. Not consuming, so apps still get Super.
o.rebind("SUPER + SUPER_L", "Omarchy menu", "omarchy-menu toggle root", { release = true, non_consuming = true })
o.rebind("SUPER + SUPER_R", nil, "omarchy-menu toggle root", { release = true, non_consuming = true })
-- Keep this one last: rebinding makes Hyprland look at the keys that are down, so a
-- reload while Super is held, as Super + L can do, does not open the menu afterwards.
o.rebind("SUPER + SPACE", "Apps", { ipc = "omarchy.dock.apps" })

-- The title bar: our plugin in titlebar/, which ./install.sh --titlebar builds and
-- turns on. Without it, Omarchy's own bars stay, on floating windows only.
local HOME = os.getenv("HOME")
local TITLEBAR = HOME .. "/.local/lib/sea-glass/titlebar.so"
-- "on", or the one session that is trying it out.
local TITLEBAR_CHOICE = HOME .. "/.config/sea-glass/titlebar"
-- A plugin that crashes takes Hyprland along, at every login. So this file names the
-- session that is loading it, and goes once that session has run for a while. Left
-- over from an earlier session, it means that one did not get that far.
local TITLEBAR_LOADING = HOME .. "/.local/state/sea-glass/titlebar-loading"

local function first_line(path)
  local file = io.open(path, "r")
  local line = file and file:read("*l")
  if file then
    file:close()
  end
  return line
end

local function titlebar_wanted()
  local session = os.getenv("HYPRLAND_INSTANCE_SIGNATURE")
  local choice = first_line(TITLEBAR_CHOICE)
  if not session or (choice ~= "on" and choice ~= session) or not first_line(TITLEBAR) then
    return false
  end
  if hl.plugin.seaglassbar then
    return true
  end
  local before = first_line(TITLEBAR_LOADING)
  if before then
    return before == session
  end
  local now = io.open(TITLEBAR_LOADING, "w")
  if not now then
    return false
  end
  now:write(session, "\n")
  now:close()
  return true
end

local function titlebar()
  if not titlebar_wanted() then
    return
  end
  hl.plugin.load(TITLEBAR)
  -- Hyprland loads it after this file and then reads this file again.
  if not hl.plugin.seaglassbar then
    return
  end
  hl.timer(function() os.remove(TITLEBAR_LOADING) end, { type = "oneshot", timeout = 10000 })
  if hl.plugin.hyprbars then
    hl.config({ plugin = { hyprbars = { enabled = false } } })
  end

  local maximize = [[hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle", window = "address:%WINDOW%" }))]]
  hl.config({
    plugin = {
      seaglassbar = {
        enabled = true,
        bar_height = 30, -- what Omarchy counts on when it floats a workspace
        -- The background of the terminal in foot.ini, so that the two are one pane.
        bar_color = own_glass and "rgba(12141585)" or "rgba(121415a8)",
        col = { text = "rgba(ffffffe6)", text_inactive = "rgba(ffffff99)" },
        bar_text_font = "Inter",
        bar_text_size = 13,
        bar_text_weight = "medium",
        bar_text_align = "left",
        bar_app_icon = true,
        bar_padding = 10,
        bar_button_padding = 6,
        button_rounding = 6,
        button_hover_color = "rgba(6c72744d)",
        on_double_click = maximize,
      },
    },
  })
  -- From right to left.
  for _, button in ipairs({
    { "close", "×", [[hl.dispatch(hl.dsp.window.close({ window = "address:%WINDOW%" }))]] },
    -- Keeps the bar and the taskbar. Super + F is the full screen without them.
    { "maximize", "□", maximize },
    { "tile", "◫", [[hl.dispatch(hl.dsp.window.float({ action = "toggle", window = "address:%WINDOW%" }))]] },
    { "minimize", "−", [[seaglass.minimize("%WINDOW%")]] },
  }) do
    hl.plugin.seaglassbar.add_button({ shape = button[1], icon = button[2], action = button[3], fg_color = "rgba(ffffffff)", size = 22 })
  end

  -- What floats over everything else stays bare.
  hl.window_rule({ match = { tag = "pip" }, ["seaglassbar:no_bar"] = true })
  hl.window_rule({ match = { class = "^WebcamOverlay-(small|medium|large)$" }, ["seaglassbar:no_bar"] = true })
  hl.window_rule({ match = { title = "^Hermes HUD$" }, ["seaglassbar:no_bar"] = true })
end

-- Omarchy sets up its bars after the theme and your own files, so ours follow that.
local found, modes = pcall(require, "default.hypr.workspace-modes")
if found and o.workspace_mode then
  -- Super + L gives a workspace new columns.
  local workspace_mode = o.workspace_mode
  o.workspace_mode = function(...)
    workspace_mode(...)
    fit_soon()
  end
end
if found and modes.apply then
  local apply = modes.apply
  modes.apply = function(...)
    apply(...)
    titlebar()
  end
else
  titlebar()
end
