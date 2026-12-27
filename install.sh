#!/usr/bin/env bash
# Install or update everything in this repo: the theme, the shell plugins, the
# UI font, and later the apps. Safe to run again.
#
#   ./install.sh                 install or update
#   ./install.sh --glass frost   the same, with Hyprland's own frosted glass
#   ./install.sh --glass own     back to our own glass shader (the default)
#   ./install.sh --titlebar off  no title bars of ours: Omarchy's own, on floating
#                                windows only. Later installs leave it that way
#   ./install.sh --titlebar on   ours again, on every window (the default)
#   ./install.sh --titlebar try  the same, in this session only
#   ./install.sh --check         change nothing; report what is and isn't in place
#
# The first run saves the settings it changes; ./uninstall.sh restores them.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
THEME_DIR="$HOME/.config/omarchy/themes/sea-glass"
PLUGIN_DIR="$HOME/.config/omarchy/plugins"
SHELL_JSON="$HOME/.config/omarchy/shell.json"
LOOKNFEEL="$HOME/.config/hypr/looknfeel.lua"
FONT_RULE="$HOME/.config/fontconfig/conf.d/60-sea-glass.conf"
GLOW=/usr/local/lib/sea-glass/inset-glow
TEXT=/usr/local/lib/sea-glass/soft-text
LOCK=/usr/local/lib/sea-glass/lock-face
FACE=/usr/local/lib/sea-glass/lock
HOOK=/etc/pacman.d/hooks/sea-glass.hook
CARD=/usr/local/lib/sea-glass/card.frag.qsb
SHADER="$HOME/.config/hypr/shaders/acrylicfinish.frag"
BLUR="$HOME/.config/hypr/shaders/blur2.frag"
CHOICE="$HOME/.config/sea-glass/glass"
TITLEBAR="$HOME/.local/lib/sea-glass/titlebar.so"
TITLEBAR_BUILT="$HOME/.local/lib/sea-glass/titlebar.built"
TITLEBAR_CHOICE="$HOME/.config/sea-glass/titlebar"
TITLEBAR_LOADING="$HOME/.local/state/sea-glass/titlebar-loading"
BACKUP="$HOME/.local/state/sea-glass/backup"
LAYOUTS="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/workspace-layouts"

say() { printf '\033[1m==>\033[0m %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

hyprland_version() { hyprctl version -j | jq -r .version; }
glass() { cat "$CHOICE" 2>/dev/null || echo own; }
our_shader() { grep -qs '^// sea-glass:' "$SHADER"; }
our_blur() { grep -qs '^// Sea Glass:' "$BLUR"; }
plugins() { for m in "$REPO"/plugins/*/manifest.json; do basename "$(dirname "$m")"; done; }

# Change shell.json the way Omarchy's own commands do: a new file moved over the old
# one, so the running shell never reads half a file, and a link to dotfiles stays.
edit_shell_json() {
  local target new
  target=$(readlink -f "$SHELL_JSON")
  new=$(mktemp "$target.XXXXXX")
  if ! jq "$@" "$target" >"$new"; then rm -f "$new"; die "could not change $SHELL_JSON; nothing in it was changed"; fi
  mv "$new" "$target"
  omarchy-shell -q shell reloadConfig
}
# The plugins the running shell does not have on. It answers before it has read them all.
plugins_off() {
  local list p
  list=$(omarchy plugin list --json 2>/dev/null) || list='[]'
  for p in $(plugins); do
    jq -e --arg id "$p" 'any(.[]; .id == $id and .enabled)' <<<"$list" >/dev/null 2>&1 || echo "$p"
  done
}

# Hyprland answers slowly while it loads something, so don't stop at one missed answer.
reload_until() {
  hyprctl reload >/dev/null 2>&1 || true
  for _ in {1..20}; do
    if "$@"; then return; fi
    sleep 0.5
  done
  return 1
}
titlebar_gone() { hyprctl plugin list -j | jq -e 'all(.[]?; .name != "seaglassbar")' >/dev/null 2>&1; }
titlebar_loaded() { hyprctl plugin list -j | jq -e 'any(.[]?; .name == "seaglassbar")' >/dev/null 2>&1; }

# The title bar runs inside Hyprland, so it is built here, for exactly the Hyprland
# that is running.
titlebar() {
  local installed running build stamp c missing=()
  mkdir -p "${TITLEBAR_CHOICE%/*}" "${TITLEBAR_LOADING%/*}"
  if [[ $1 == off ]]; then
    echo off >"$TITLEBAR_CHOICE"
    rm -f "$TITLEBAR_LOADING"
    if reload_until titlebar_gone; then say "Title bars are off"; else say "Title bars are off from your next login"; fi
    return
  fi
  grep -qs seaglassbar "$HOME/.local/state/omarchy/current/theme/hyprland.lua" ||
    die "the Sea Glass theme is not active, or an older one is. Run ./install.sh first"
  running=$(hyprctl version -j 2>/dev/null | jq -r .commit 2>/dev/null) || die "Hyprland does not answer. Run this in a terminal on your desktop"
  installed=$(sed -n 's/^#define GIT_COMMIT_HASH *"\(.*\)"/\1/p' /usr/include/hyprland/src/version.h 2>/dev/null) || true
  [[ -n $installed ]] || die "no Hyprland headers in /usr/include/hyprland, so the title bar can't be built"
  [[ $installed == "$running" ]] || die "Hyprland was updated since you logged in. Log out and in, then run this again"

  # Nothing new since the last time: leave the one that is loaded alone.
  stamp="$running $(cd "$REPO/titlebar" && cat -- * | sha256sum)"
  if [[ $1 == on && -f $TITLEBAR && $(cat "$TITLEBAR_BUILT" 2>/dev/null) == "$stamp" ]] && titlebar_loaded; then
    echo on >"$TITLEBAR_CHOICE"
    say "Title bars are on"
    return
  fi

  for c in cmake:cmake g++:gcc make:make pkg-config:pkgconf; do command -v "${c%:*}" >/dev/null || missing+=("${c#*:}"); done
  if (( ${#missing[@]} )); then
    say "Installing what the title bar is built with: ${missing[*]} (needs sudo)"
    sudo pacman -S --needed --noconfirm "${missing[@]}" || die "could not install ${missing[*]}, so the title bar can't be built"
  fi

  say "Building the title bar (about a minute)"
  build=$(mktemp -d)
  if ! { cmake -S "$REPO/titlebar" -B "$build" -DCMAKE_BUILD_TYPE=Release && cmake --build "$build" -j "$(nproc)"; } >"$build/log" 2>&1; then
    grep -m5 -iE 'error' "$build/log" >&2 || true
    die "building failed; nothing was loaded. The whole log is in $build/log"
  fi
  # One that is loaded can only be replaced after it is out.
  rm -f "$TITLEBAR_CHOICE"
  reload_until titlebar_gone || die "Hyprland does not let go of the title bar that is loaded. Log out and in, then run this again"
  install -Dm755 "$build/titlebar.so" "$TITLEBAR" || die "could not write $TITLEBAR; the title bars are off"
  echo "$stamp" >"$TITLEBAR_BUILT"
  rm -r "$build"
  rm -f "$TITLEBAR_LOADING"
  if [[ $1 == on ]]; then echo on; else hyprctl instances -j | jq -r --arg here "${HYPRLAND_INSTANCE_SIGNATURE:-}" '(map(select(.instance == $here)) + .)[0].instance'; fi >"$TITLEBAR_CHOICE"
  if ! reload_until titlebar_loaded; then
    rm -f "$TITLEBAR_CHOICE" "$TITLEBAR_LOADING"
    hyprctl configerrors >&2
    die "Hyprland did not load the title bar; it is off again"
  fi
  if [[ $1 == try ]]; then say "Title bars are on until you log out. To keep them: ./install.sh --titlebar on"; else say "Title bars are on"; fi
}

check() {
  local ok=0 p
  report() { if "${@:2}" >/dev/null 2>&1; then echo "ok       $1"; else echo "MISSING  $1"; ok=1; fi; }
  echo "Hyprland $(hyprland_version)"
  report "theme files" test -f "$THEME_DIR/hyprland.lua"
  echo "Layout of workspaces without one of their own: $(omarchy hyprland workspace layout default)"
  report "font Inter" sh -c 'fc-list :family=Inter | grep -q .'
  report "the shell's text in Inter" sh -c "fc-match -f '%{family[0]}' monospace:prgname=quickshell | grep -qx Inter"
  echo "Glass: $(glass)"
  if [[ $(glass) == own ]]; then
    report "glass shader for Hyprland" our_shader
    report "lighter blur for Hyprland" cmp -s "$REPO/shaders/blur2.frag" "$BLUR"
    report "Hyprland uses it" sh -c "hyprctl getoption decoration:blur:variant | grep -q acrylic"
    report "light for the launcher, dropdowns and dock" test -f "$CARD"
  fi
  case $(cat "$TITLEBAR_CHOICE" 2>/dev/null) in
    off) echo "Title bars: off, as you chose. To turn them on: ./install.sh --titlebar on" ;;
    "") echo "Title bars: not set up"; report "title bar loaded" titlebar_loaded ;;
    on) echo "Title bars: on"; report "title bar loaded" titlebar_loaded ;;
    *) echo "Title bars: tried out in one session"; report "title bar loaded" titlebar_loaded ;;
  esac
  if [[ -f $TITLEBAR_LOADING ]] && ! titlebar_loaded; then
    echo "         Hyprland stopped within 10 seconds of loading them, so they stay off."
    echo "         To try again: ./install.sh --titlebar on"
  fi
  report "light on the launcher and dropdowns" "$GLOW" check
  report "lighter headings, calm hovers, squarer switches, opening animation" "$TEXT" check
  report "lock screen" "$LOCK" check
  report "lock screen files" diff -rq "$REPO/shell/lock" "$FACE"
  report "all return after updates" cmp -s "$REPO/shell/sea-glass.hook" "$HOOK"
  report "icon set" bash "$REPO/icons/install.sh" --check
  for p in $(plugins); do
    report "plugin $p installed" omarchy plugin validate "$PLUGIN_DIR/$p"
    report "plugin $p turned on" sh -c "omarchy plugin list --json | jq -e 'any(.[]; .id == \"$p\" and .enabled)'"
    [[ $p != seaglass.unlock ]] || continue # only on screen behind the lock
    report "plugin $p on screen" sh -c "hyprctl layers | grep -q '${p/./-}'"
  done
  echo; echo "Hyprland config errors:"; hyprctl configerrors
  echo; echo "Layers on screen (the frost rules match on these names):"
  hyprctl layers | grep -o 'namespace: [^,]*' | sort -u
  return $ok
}

case ${1:-} in
  "") ;;
  --check) check; exit ;;
  --glass)
    [[ ${2:-} == own || ${2:-} == frost ]] || die "--glass takes own or frost"
    mkdir -p "$(dirname "$CHOICE")"
    echo "$2" >"$CHOICE"
    ;;
  --titlebar)
    [[ ${2:-} == try || ${2:-} == on || ${2:-} == off ]] || die "--titlebar takes try, on or off"
    for c in hyprctl jq; do command -v "$c" >/dev/null || die "missing command: $c"; done
    titlebar "$2"
    exit
    ;;
  -h | --help) sed -n '2,14p' "$0"; exit ;;
  *) die "unknown option: $1" ;;
esac

# ------------------------------------------------------------ requirements --
for c in omarchy hyprctl jq fc-list; do command -v "$c" >/dev/null || die "missing command: $c"; done
[[ -f $SHELL_JSON ]] || die "no $SHELL_JSON; this needs Omarchy 4.6.1 or newer"
version=$(hyprland_version)
[[ $(printf '%s\n' 0.57.0 "$version" | sort -V | head -1) == 0.57.0 ]] ||
  die "Hyprland $version is too old; the frosted blur needs 0.57 (Omarchy 4.6.1)"
[[ ! -d $HOME/.local/state/apollo-theme ]] ||
  die "Apollo is still installed. Remove it first: git show 270276c:uninstall.sh | bash"

# ------------------------------------------------------------------ backup --
if [[ ! -f $BACKUP/.done ]]; then
  say "Saving your current settings to $BACKUP"
  mkdir -p "$BACKUP"
  cp "$SHELL_JSON" "$BACKUP/shell.json"
  cp "$HOME/.local/state/omarchy/current/theme.name" "$BACKUP/theme" 2>/dev/null || true
  omarchy dock visibility >"$BACKUP/dock" 2>/dev/null || true
  omarchy hyprland window transparency >"$BACKUP/transparency" 2>/dev/null || true
  omarchy hyprland corners >"$BACKUP/corners" 2>/dev/null || true
  gsettings get org.gnome.desktop.interface font-name >"$BACKUP/gtk-font" 2>/dev/null || true
  touch "$BACKUP/.done"
fi

# -------------------------------------------------------------------- font --
if [[ -z $(fc-list :family=Inter) ]]; then
  say "Installing the Inter font"
  sudo pacman -S --needed --noconfirm inter-font
fi
install -Dm644 "$REPO/fonts/60-sea-glass.conf" "$FONT_RULE"
fc-cache
gsettings set org.gnome.desktop.interface font-name 'Inter 11' 2>/dev/null || true

# ------------------------------------------------------------------- theme --
say "Installing the theme"
mkdir -p "$THEME_DIR"
cp -r "$REPO"/theme/. "$THEME_DIR/"

# Hyprland loads a file in this folder instead of its built-in shader of the same
# name. It is not documented, so --glass frost goes back to what Hyprland has.
if [[ $(glass) == own && -f $SHADER ]] && ! our_shader; then
  say "You have your own $SHADER, so the glass is Hyprland's frost"
  own=false
elif [[ $(glass) == own ]]; then
  own=true
  mkdir -p "$(dirname "$SHADER")"
  scale=$(hyprctl monitors -j | jq -r 'map(.scale) | max // 1')
  tomls=("$THEME_DIR/shell.toml")
  [[ ! -f $HOME/.config/omarchy/shell.toml ]] || tomls+=("$HOME/.config/omarchy/shell.toml")
  "$REPO/shaders/build" hyprland "$scale" "${tomls[@]}" >"$SHADER.new"
  mv "$SHADER.new" "$SHADER"
  # A lighter step of Hyprland's blur. The glass works without it, so your own stays.
  if [[ ! -f $BLUR ]] || our_blur; then install -m644 "$REPO/shaders/blur2.frag" "$BLUR"; fi
else
  own=false
  if our_shader; then rm "$SHADER"; fi
  if our_blur; then rm "$BLUR"; fi
fi
if [[ $own == false ]]; then
  # Frost lets white pages through as they are, so it needs a denser glass.
  sed -i 's/^local own_glass = true$/local own_glass = false/' "$THEME_DIR/hyprland.lua"
  sed -i -E 's/^light = .*/light = 0/; s/^(background-alpha = )0\.46$/\10.6/' "$THEME_DIR/shell.toml"
  sed -i 's/^alpha=0\.52$/alpha=0.66/' "$THEME_DIR/foot.ini"
fi

# Your own looknfeel.lua loads after the theme and would win.
if [[ -f $LOOKNFEEL ]]; then
  sed -i -E 's/^(\s*)((gaps_in|gaps_out|border_size|rounding|rounding_power)\s*=.*)$/\1-- seaglass: \2/' "$LOOKNFEEL"
fi

# The theme makes scrolling the default layout, but one you chose before in Omarchy's
# menu or in looknfeel.lua would win. Set aside once, so a default you choose from now
# on stays. The layouts of single workspaces are saved too, and keep working.
if [[ ! -d $BACKUP/layouts ]]; then
  rm -rf "$BACKUP/layouts.new"
  mkdir -p "$BACKUP/layouts.new"
  for f in "$LAYOUTS"/*.lua; do
    [[ ! -f $f ]] || cp "$f" "$BACKUP/layouts.new/"
  done
  mv "$BACKUP/layouts.new" "$BACKUP/layouts"
  rm -f "$LAYOUTS/default.lua"
  [[ ! -f $LOOKNFEEL ]] || sed -i -E 's/^(\s*)(layout\s*=\s*"[a-z]+"\s*,?\s*(--.*)?)$/\1-- seaglass: \2/' "$LOOKNFEEL"
fi
omarchy hyprland window transparency opaque >/dev/null
omarchy hyprland corners theme >/dev/null

# ----------------------------------------------------------------- plugins --
say "Installing the shell plugins"
mkdir -p "$PLUGIN_DIR"
for p in $(plugins); do
  omarchy plugin validate "$REPO/plugins/$p" >/dev/null || die "plugin $p is not valid for this Omarchy version"
  ! diff -rq "$REPO/plugins/$p" "$PLUGIN_DIR/$p" >/dev/null 2>&1 || continue
  # The running shell watches this folder, but not names that start with a dot.
  rm -rf "${PLUGIN_DIR:?}/.$p.new"
  cp -r "$REPO/plugins/$p" "$PLUGIN_DIR/.$p.new"
  rm -rf "${PLUGIN_DIR:?}/$p"
  mv "$PLUGIN_DIR/.$p.new" "$PLUGIN_DIR/$p"
done

# The dock reads its pins from shell.json. Until you pin something they are only
# in Omarchy's defaults, so write them down once.
if ! jq -e '.dock.pinned' "$SHELL_JSON" >/dev/null; then
  mapfile -t pins < <(omarchy dock pinned)
  (( ${#pins[@]} == 0 )) || omarchy dock pinned "${pins[@]}" >/dev/null
fi

# The theme makes the "opaque" bar fully clear, so its icons stay white; the
# "clear" setting would pick their colour from the wallpaper. The dock replaces
# both Omarchy's own dock and the bar's workspace switcher.
#
# Plugins are turned on here too, because "omarchy plugin enable" refuses one the
# running shell has not found yet. The shell reads this list when it restarts below.
edit_shell_json --argjson ours "$(plugins | jq -R . | jq -s .)" '.bar.background = "opaque"
  | .bar.layout |= with_entries(.value |= if type == "array" then map(select((.id? // .) != "omarchy.workspaces")) else . end)
  | .plugins = reduce $ours[] as $id (.plugins // []; if any(.[]; .id? == $id) then . else . + [{id: $id}] end)
  | if .disabledPlugins then .disabledPlugins -= $ours else . end'
omarchy dock visibility off >/dev/null

# ------------------------------------------------------------- lock screen --
# Before Omarchy's shell is touched for anything else, and on its own, because a lock
# screen has to work: these files only draw, over Omarchy's own lock, which stays.
if ! diff -rq "$REPO/shell/lock" "$FACE" >/dev/null 2>&1 || ! cmp -s "$REPO/shell/lock-face" "$LOCK" || ! "$LOCK" check; then
  say "Adding our lock screen on top of Omarchy's own (needs sudo)"
  sudo rm -rf "$FACE" &&
    sudo install -d "$FACE" &&
    sudo install -m644 "$REPO"/shell/lock/* "$FACE/" &&
    sudo install -Dm755 "$REPO/shell/lock-face" "$LOCK" &&
    sudo "$LOCK" apply || say "Skipped: you keep Omarchy's own lock screen"
fi

# ------------------------------------------------------- Omarchy's own shell --
# Omarchy draws the launcher, menus and dropdowns itself, so the light on them
# is a small addition to its own card component. The shade of small headings and
# of hovered buttons, and the roundness of switches, are small edits where they are
# fixed. No other system files are changed; a pacman
# hook does both again after an Omarchy update.
if ! cmp -s "$REPO/shell/inset-glow" "$GLOW" || ! cmp -s "$REPO/shell/sea-glass.hook" "$HOOK" || ! "$GLOW" check ||
  ! cmp -s "$REPO/shell/soft-text" "$TEXT" || ! "$TEXT" check || ! cmp -s "$REPO/shell/card.frag.qsb" "$CARD"; then
  say "Adding the light, lighter small headings, calm hovers, squarer switches and an opening animation to Omarchy's shell (needs sudo)"
  sudo install -Dm644 "$REPO/shell/card.frag.qsb" "$CARD" &&
    sudo install -Dm755 "$REPO/shell/inset-glow" "$GLOW" &&
    sudo install -Dm644 "$REPO/shell/sea-glass.hook" "$HOOK" &&
    sudo "$GLOW" apply || say "Skipped: the launcher, dropdowns and dock get the glass without the light"
  sudo install -Dm755 "$REPO/shell/soft-text" "$TEXT" && sudo "$TEXT" apply ||
    say "Skipped: small headings, hovers and switches stay as Omarchy made them"
fi

# -------------------------------------------------------------------- apps --
# An app lives in apps/<name>/ and brings its own install.sh.
for app in "$REPO"/apps/*/install.sh; do
  [[ -f $app ]] || continue
  say "Installing $(basename "$(dirname "$app")")"
  bash "$app"
done

# ------------------------------------------------------------------- icons --
# Before the theme is set, which draws the icons in its colors.
say "Installing the icons"
bash "$REPO/icons/install.sh" || say "Skipped: the apps keep the icons they had"

# ------------------------------------------------------------------- apply --
say "Applying"
# Setting the theme you already have moves Omarchy on to the next wallpaper. An
# update should keep the one you chose.
[[ $(cat "$HOME/.local/state/omarchy/current/theme.name" 2>/dev/null) != sea-glass ]] ||
  export OMARCHY_THEME_SKIP_BACKGROUND=1
omarchy theme set "Sea Glass"
hyprctl reloadshaders >/dev/null || true
omarchy restart shell >/dev/null || say "Omarchy's shell had trouble restarting. If the bar is missing, run: omarchy restart shell"
for _ in {1..40}; do
  off=$(plugins_off)
  [[ -n $off ]] || break
  sleep 0.5
done
[[ -z $off ]] || say "Not running in Omarchy's shell: ${off//$'\n'/, }. Send the output of ./install.sh --check"
# Last, because a fault in it takes the whole session along.
if [[ $(cat "$TITLEBAR_CHOICE" 2>/dev/null) == off ]]; then
  say "Title bars stay off, as you chose. To turn them on: ./install.sh --titlebar on"
elif [[ -f $TITLEBAR_LOADING ]] && ! titlebar_loaded; then
  say "Title bars stay off: Hyprland stopped right after loading them last time. To try again: ./install.sh --titlebar on"
else
  (titlebar on) || say "Skipped: no title bars of our own, only Omarchy's on floating windows"
fi
say "Done."
say "Check the result with ./install.sh --check"
