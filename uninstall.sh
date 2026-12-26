#!/usr/bin/env bash
# Remove everything install.sh put in place and restore the settings it saved.
# The Inter font package stays installed.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_DIR="$HOME/.config/omarchy/plugins"
SHELL_JSON="$HOME/.config/omarchy/shell.json"
LOOKNFEEL="$HOME/.config/hypr/looknfeel.lua"
STATE="$HOME/.local/state/sea-glass"
BACKUP="$STATE/backup"

say() { printf '\033[1m==>\033[0m %s\n' "$*"; }
[[ -f $BACKUP/.done ]] || { echo "nothing to undo: no backup in $BACKUP" >&2; exit 1; }
saved() { cat "$BACKUP/$1" 2>/dev/null || true; }

for app in "$REPO"/apps/*/uninstall.sh; do
  [[ -f $app ]] && bash "$app"
done

say "Turning off the title bars"
rm -f "$HOME/.config/sea-glass/titlebar"
hyprctl reload >/dev/null 2>&1 || true
rm -rf "$HOME/.local/lib/sea-glass"

say "Restoring your icons"
bash "$REPO/icons/uninstall.sh" || true

say "Removing the plugins"
for m in "$REPO"/plugins/*/manifest.json; do
  p=$(basename "$(dirname "$m")")
  omarchy plugin disable "$p" >/dev/null 2>&1 || true
  rm -rf "${PLUGIN_DIR:?}/$p"
done

GLOW=/usr/local/lib/sea-glass/inset-glow
if [[ -f ${GLOW%/*}/lock-face ]]; then
  say "Going back to Omarchy's own lock screen (needs sudo)"
  sudo "${GLOW%/*}/lock-face" remove
  sudo rm -rf "${GLOW%/*}/lock-face" "${GLOW%/*}/lock"
fi
if [[ -f $GLOW ]]; then
  say "Removing the light, lighter headings, hovers and switches from Omarchy's shell (needs sudo)"
  sudo "$GLOW" remove
  if [[ -f ${GLOW%/*}/soft-text ]]; then sudo "${GLOW%/*}/soft-text" remove; fi
  sudo rm -rf /etc/pacman.d/hooks/sea-glass.hook "$(dirname "$GLOW")"
fi

say "Restoring your settings"
cp "$SHELL_JSON" "$SHELL_JSON.sea-glass" # in case you changed the bar since
cat "$BACKUP/shell.json" >"$SHELL_JSON"
if [[ -f $LOOKNFEEL ]]; then sed -i -E 's/^(\s*)-- seaglass: /\1/' "$LOOKNFEEL"; fi
# Layouts you gave to other workspaces since then stay.
LAYOUTS="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/workspace-layouts"
for f in "$BACKUP"/layouts/*.lua; do
  [[ ! -f $f ]] || install -Dm644 "$f" "$LAYOUTS/${f##*/}"
done
value=$(saved dock); [[ -z $value ]] || omarchy dock visibility "$value" >/dev/null || true
value=$(saved transparency); [[ -z $value ]] || omarchy hyprland window transparency "$value" >/dev/null || true
value=$(saved corners); [[ -z $value ]] || omarchy hyprland corners "$value" >/dev/null || true
value=$(saved gtk-font); [[ -z $value ]] || gsettings set org.gnome.desktop.interface font-name "$value" || true
rm -f "$HOME/.config/fontconfig/conf.d/60-sea-glass.conf"

theme=$(saved theme)
omarchy theme set "${theme:-Tokyo Night}"
SHADER="$HOME/.config/hypr/shaders/acrylicfinish.frag"
if grep -qs '^// sea-glass:' "$SHADER"; then
  rm "$SHADER"
  rmdir "${SHADER%/*}" 2>/dev/null || true
  hyprctl reloadshaders >/dev/null || true
fi
rm -rf "$HOME/.config/omarchy/themes/sea-glass" "$HOME/.config/sea-glass" "$STATE"
omarchy restart shell >/dev/null || true
say "Sea Glass removed. Your last bar layout is kept in $SHELL_JSON.sea-glass"
