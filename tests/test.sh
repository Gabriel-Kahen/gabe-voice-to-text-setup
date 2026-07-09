#!/usr/bin/env bash
set -Eeuo pipefail

ROOT=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
failures=0

check() {
  local name=$1
  shift
  printf 'check: %s ... ' "$name"
  if "$@"; then
    printf 'ok\n'
  else
    printf 'FAILED\n'
    failures=$((failures + 1))
  fi
}

check "Bash installer syntax" bash -n "$ROOT/install.sh"
check "Bash uninstaller syntax" bash -n "$ROOT/uninstall.sh"
check "POSIX controller syntax" sh -n "$ROOT/bin/f5-voice-to-text"
check "POSIX paste wrapper syntax" sh -n "$ROOT/libexec/wtype"
check "Python overlay syntax" python3 -m py_compile "$ROOT/bin/f5-vtt-overlay"
check "SVG is valid XML" python3 -c 'import sys, xml.etree.ElementTree as E; E.parse(sys.argv[1])' "$ROOT/docs/overlay-preview.svg"
check "service suppresses transcript logs" grep -Fqx 'StandardOutput=null' "$ROOT/systemd/hyprvoice.service"
check "service suppresses transcript errors" grep -Fqx 'StandardError=null' "$ROOT/systemd/hyprvoice.service"
check "config is offline" grep -Fqx 'provider = "whisper-cpp"' "$ROOT/config/config.toml"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp" "$ROOT/bin/__pycache__"' EXIT

dry_run_hyprland() {
  HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/config" XDG_DATA_HOME="$tmp/data" \
    "$ROOT/install.sh" --dry-run --skip-deps --skip-downloads --no-start \
    --non-interactive --desktop hyprland --hotkey ctrl+alt+space >"$tmp/hyprland.out"
  grep -Fq 'shortcut CTRL+ALT+SPACE' "$tmp/hyprland.out" &&
    grep -Fq 'Hyprland press/release binding' "$tmp/hyprland.out" &&
    [[ ! -e "$tmp/home/.local" ]]
}
check "Hyprland dry-run and hotkey normalization" dry_run_hyprland

dry_run_gnome() {
  HOME="$tmp/home2" XDG_CONFIG_HOME="$tmp/config2" XDG_DATA_HOME="$tmp/data2" \
    "$ROOT/install.sh" --dry-run --skip-deps --skip-downloads --no-start \
    --non-interactive --desktop gnome --hotkey super+v >"$tmp/gnome.out"
  grep -Fq 'shortcut SUPER+V' "$tmp/gnome.out" &&
    grep -Fq 'register GNOME toggle shortcut SUPER+V as <Super>v' "$tmp/gnome.out"
}
check "GNOME dry-run binding" dry_run_gnome

sway_install_and_restore() {
  local home="$tmp/sway-home" config="$tmp/sway-config"
  local fake_bin="$tmp/fake-bin"
  mkdir -p "$config/hyprvoice" "$config/systemd/user" "$home/.local/bin" "$fake_bin"
  cat >"$fake_bin/systemctl" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE_SYSTEMCTL_LOG"
case "$*" in
  *' is-enabled hyprvoice.service') printf 'enabled\n' ;;
  *' is-active hyprvoice.service') printf 'active\n' ;;
esac
exit 0
SH
  printf '#!/bin/sh\nexit 0\n' >"$fake_bin/wtype"
  chmod 755 "$fake_bin/systemctl"
  chmod 755 "$fake_bin/wtype"
  printf 'original config\n' >"$config/hyprvoice/config.toml"
  printf 'original service\n' >"$config/systemd/user/hyprvoice.service"
  printf 'original controller\n' >"$home/.local/bin/f5-voice-to-text"
  HOME="$home" XDG_CONFIG_HOME="$config" PATH="$fake_bin:$PATH" FAKE_SYSTEMCTL_LOG="$tmp/systemctl.log" "$ROOT/install.sh" --skip-deps \
    --skip-downloads --no-start --non-interactive --desktop sway \
    --hotkey ctrl+alt+space >"$tmp/sway-install.out"
  grep -Fq 'bindsym Ctrl+Mod1+space exec' "$config/f5-voice-to-text/sway.conf" || return 1
  HOME="$home" XDG_CONFIG_HOME="$config" PATH="$fake_bin:$PATH" FAKE_SYSTEMCTL_LOG="$tmp/systemctl.log" "$ROOT/uninstall.sh" >"$tmp/sway-uninstall.out"
  grep -Fqx 'original config' "$config/hyprvoice/config.toml" &&
    grep -Fqx 'original service' "$config/systemd/user/hyprvoice.service" &&
    grep -Fqx 'original controller' "$home/.local/bin/f5-voice-to-text" &&
    grep -Fqx -- '--user enable hyprvoice.service' "$tmp/systemctl.log" &&
    grep -Fqx -- '--user start hyprvoice.service' "$tmp/systemctl.log"
}
check "Sway key mapping and original-file restore" sway_install_and_restore

invalid_hotkey_fails() {
  HOME="$tmp/home3" "$ROOT/install.sh" --dry-run --skip-deps --skip-downloads \
    --non-interactive --hotkey 'SUPER++V' >"$tmp/invalid.out" 2>&1 && return 1
  grep -Fq 'Invalid hotkey' "$tmp/invalid.out"
}
check "invalid hotkey is rejected" invalid_hotkey_fails

if command -v shellcheck >/dev/null 2>&1; then
  check "ShellCheck" shellcheck -x "$ROOT/install.sh" "$ROOT/uninstall.sh" "$ROOT/bin/f5-voice-to-text" "$ROOT/libexec/wtype"
else
  printf 'check: ShellCheck ... skipped (not installed)\n'
fi

if ((failures)); then
  printf '\n%d check(s) failed.\n' "$failures" >&2
  exit 1
fi
printf '\nAll checks passed.\n'
