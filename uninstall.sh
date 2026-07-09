#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT="f5-voice-to-text"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA_HOME="$HOME/.local/share/$PROJECT"
PROJECT_CONFIG_HOME="$CONFIG_HOME/$PROJECT"
SYSTEMD_HOME="$CONFIG_HOME/systemd/user"
BIN_HOME="$HOME/.local/bin"

say() { printf '\n==> %s\n' "$*"; }

restore_original() {
  local destination=$1 manifest=$2 original
  [[ -f "$manifest" ]] || return
  original=$(cat "$manifest")
  if [[ "$original" == __NONE__ ]]; then
    rm -f "$destination"
  elif [[ -e "$original" || -L "$original" ]]; then
    rm -f "$destination"
    mv "$original" "$destination"
  else
    printf 'Warning: original backup is missing: %s\n' "$original" >&2
  fi
}

say "Stopping the service"
systemctl --user disable --now hyprvoice.service >/dev/null 2>&1 || true
restore_original "$SYSTEMD_HOME/hyprvoice.service" "$PROJECT_CONFIG_HOME/original-hyprvoice-service"
systemctl --user daemon-reload >/dev/null 2>&1 || true
if [[ -f "$PROJECT_CONFIG_HOME/original-service-enabled" ]]; then
  original_enabled=$(cat "$PROJECT_CONFIG_HOME/original-service-enabled")
  case "$original_enabled" in
    enabled) systemctl --user enable hyprvoice.service >/dev/null 2>&1 || true ;;
    enabled-runtime) systemctl --user enable --runtime hyprvoice.service >/dev/null 2>&1 || true ;;
    disabled|not-found) systemctl --user disable hyprvoice.service >/dev/null 2>&1 || true ;;
  esac
fi
if [[ -f "$PROJECT_CONFIG_HOME/original-service-active" ]] && [[ "$(cat "$PROJECT_CONFIG_HOME/original-service-active")" == active ]]; then
  systemctl --user start hyprvoice.service >/dev/null 2>&1 || true
fi

say "Removing shortcut integration"
hypr_source="source = $PROJECT_CONFIG_HOME/hyprland.conf"
sway_include="include $PROJECT_CONFIG_HOME/sway.conf"
if [[ -f "$CONFIG_HOME/hypr/hyprland.conf" ]]; then
  sed -i "\|^${hypr_source//|/\\|}$|d" "$CONFIG_HOME/hypr/hyprland.conf"
  if command -v hyprctl >/dev/null; then
    hyprctl reload >/dev/null 2>&1 || true
  fi
fi
if [[ -f "$CONFIG_HOME/sway/config" ]]; then
  sed -i "\|^${sway_include//|/\\|}$|d" "$CONFIG_HOME/sway/config"
  if command -v swaymsg >/dev/null; then
    swaymsg reload >/dev/null 2>&1 || true
  fi
fi

if command -v gsettings >/dev/null 2>&1; then
  path="/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/f5-voice-to-text/"
  current=$(gsettings get org.gnome.settings-daemon.plugins.media-keys custom-keybindings 2>/dev/null || echo '[]')
  updated=$(python3 - "$current" "$path" <<'PY'
import ast, sys
items = ast.literal_eval(sys.argv[1].replace("@as ", ""))
print(str([item for item in items if item != sys.argv[2]]))
PY
)
  gsettings set org.gnome.settings-daemon.plugins.media-keys custom-keybindings "$updated" 2>/dev/null || true
fi

restore_original "$CONFIG_HOME/hyprvoice/config.toml" "$PROJECT_CONFIG_HOME/original-hyprvoice-config"
restore_original "$BIN_HOME/f5-voice-to-text" "$PROJECT_CONFIG_HOME/original-controller"
rm -rf "$PROJECT_CONFIG_HOME" "$DATA_HOME"

say "Removed the integration"
printf 'Your previous Hyprvoice configuration and service were restored.\n'
printf 'The shared speech model was kept in case another setup uses it.\n'
