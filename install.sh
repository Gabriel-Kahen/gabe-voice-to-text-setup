#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT="f5-voice-to-text"
HYPRVOICE_VERSION="v1.0.2"
HYPRVOICE_SHA256="d055b01352b0cb4e50ac2e729e0e1baac259468559bb86a792b2f20f30bb6cc4"
HYPRVOICE_COMMIT="2b1c94824585f37df260b522e2c343fc1d58ef93"
WHISPER_VERSION="v1.9.1"
WHISPER_COMMIT="f049fff95a089aa9969deb009cdd4892b3e74916"
MODEL_SHA256="a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002"

ROOT=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
BIN_HOME="${HOME}/.local/bin"
# Hyprvoice 1.0.2 looks for local models under ~/.local/share regardless of
# XDG_DATA_HOME, so keep all runtime data in that standard user location.
DATA_HOME="${HOME}/.local/share/${PROJECT}"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
PROJECT_CONFIG_HOME="$CONFIG_HOME/$PROJECT"
HYPRVOICE_CONFIG_HOME="$CONFIG_HOME/hyprvoice"
SYSTEMD_HOME="$CONFIG_HOME/systemd/user"

DRY_RUN=0
SKIP_DEPS=0
SKIP_DOWNLOADS=0
NO_START=0
NON_INTERACTIVE=0
HOTKEY=""
DESKTOP_OVERRIDE=""

usage() {
  cat <<'EOF'
Install the local, private voice-to-text setup.

Usage: ./install.sh [options]
  --hotkey KEY       Set shortcut without prompting (example: SUPER+V)
  --desktop NAME     Override detection: hyprland, sway, gnome, or manual
  --dry-run          Show the plan without changing anything
  --skip-deps        Do not install operating-system packages
  --skip-downloads   Install integration files only (for development/tests)
  --no-start         Install but do not enable or start the user service
  --non-interactive  Never prompt; requires --hotkey
  --help             Show this help
EOF
}

while (($#)); do
  case "$1" in
    --hotkey) HOTKEY="${2:?--hotkey requires a value}"; shift 2 ;;
    --desktop) DESKTOP_OVERRIDE="${2:?--desktop requires a value}"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --skip-deps) SKIP_DEPS=1; shift ;;
    --skip-downloads) SKIP_DOWNLOADS=1; shift ;;
    --no-start) NO_START=1; shift ;;
    --non-interactive) NON_INTERACTIVE=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) printf 'Unknown option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
done

say() { printf '\n\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mWarning:\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31mError:\033[0m %s\n' "$*" >&2; exit 1; }

run() {
  if ((DRY_RUN)); then
    printf '  +'; printf ' %q' "$@"; printf '\n'
  else
    "$@"
  fi
}

copy_file() {
  local source=$1 destination=$2 mode=$3
  run install -Dm"$mode" "$source" "$destination"
}

detect_desktop() {
  if [[ -n "$DESKTOP_OVERRIDE" ]]; then
    printf '%s' "${DESKTOP_OVERRIDE,,}"
    return
  fi
  local desktop="${XDG_CURRENT_DESKTOP:-} ${XDG_SESSION_DESKTOP:-}"
  if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" || "${desktop,,}" == *hyprland* ]]; then
    printf 'hyprland'
  elif [[ -n "${SWAYSOCK:-}" || "${desktop,,}" == *sway* ]]; then
    printf 'sway'
  elif [[ "${desktop,,}" == *gnome* ]]; then
    printf 'gnome'
  else
    printf 'manual'
  fi
}

normalize_hotkey() {
  local raw=${1// /} key="" normalized="" token
  IFS='+' read -r -a parts <<<"${raw^^}"
  ((${#parts[@]} > 0)) || return 1
  key=${parts[-1]}
  case "$key" in
    SUPER|META|WIN|CTRL|CONTROL|ALT|SHIFT|"") return 1 ;;
    [A-Z0-9]|F[1-9]|F1[0-9]|F2[0-4]|SPACE|ENTER|RETURN|ESC|ESCAPE|TAB|BACKSPACE|DELETE|INSERT|HOME|END|PAGEUP|PAGEDOWN|UP|DOWN|LEFT|RIGHT) ;;
    *) return 1 ;;
  esac
  for ((i=0; i<${#parts[@]}-1; i++)); do
    token=${parts[i]}
    case "$token" in
      SUPER|META|WIN) token=SUPER ;;
      CTRL|CONTROL) token=CTRL ;;
      ALT|SHIFT) ;;
      *) return 1 ;;
    esac
    [[ "+$normalized+" == *"+$token+"* ]] || normalized="${normalized:+$normalized+}$token"
  done
  printf '%s%s' "${normalized:+$normalized+}" "$key"
}

prompt_hotkey() {
  local answer normalized
  if [[ -n "$HOTKEY" ]]; then
    normalized=$(normalize_hotkey "$HOTKEY") || die "Invalid hotkey '$HOTKEY'. Try SUPER+V or CTRL+ALT+SPACE."
    HOTKEY=$normalized
    return
  fi
  ((NON_INTERACTIVE == 0)) || die "--non-interactive requires --hotkey."
  while true; do
    printf '\nChoose the voice-to-text shortcut: ' >/dev/tty
    IFS= read -r answer </dev/tty || die "Could not read a hotkey. Use --hotkey SUPER+V."
    if [[ -z "${answer// /}" ]]; then
      warn "Enter the shortcut you want to use."
      continue
    fi
    if normalized=$(normalize_hotkey "$answer"); then
      printf 'Use %s? [Y/n] ' "$normalized" >/dev/tty
      IFS= read -r answer </dev/tty || true
      if [[ ! "${answer:-y}" =~ ^[Nn]$ ]]; then
        HOTKEY=$normalized
        return
      fi
    else
      warn "Use a key such as SUPER+V or CTRL+ALT+SPACE."
    fi
  done
}

detect_package_manager() {
  if command -v apt-get >/dev/null; then printf apt
  elif command -v dnf >/dev/null; then printf dnf
  elif command -v pacman >/dev/null; then printf pacman
  elif command -v zypper >/dev/null; then printf zypper
  else printf unknown
  fi
}

install_dependencies() {
  ((SKIP_DEPS == 0)) || { say "Skipping system packages"; return; }
  local manager arch
  manager=$(detect_package_manager)
  arch=$(uname -m)
  say "Installing audio, clipboard, overlay, and build dependencies ($manager)"
  case "$manager" in
    apt)
      run sudo apt-get update
      run sudo apt-get install -y bash ca-certificates curl git build-essential cmake pipewire-bin wtype wl-clipboard python3 python3-tk libnotify-bin
      [[ "$arch" == x86_64 ]] || run sudo apt-get install -y golang
      ;;
    dnf)
      run sudo dnf install -y bash ca-certificates curl git gcc gcc-c++ make cmake pipewire-utils wtype wl-clipboard python3 python3-tkinter libnotify
      [[ "$arch" == x86_64 ]] || run sudo dnf install -y golang
      ;;
    pacman)
      local -a arch_packages=(bash ca-certificates curl git base-devel cmake pipewire wtype wl-clipboard python tk libnotify)
      command -v qs >/dev/null 2>&1 || arch_packages+=(quickshell)
      run sudo pacman -S --needed --noconfirm "${arch_packages[@]}"
      [[ "$arch" == x86_64 ]] || run sudo pacman -S --needed --noconfirm go
      ;;
    zypper)
      run sudo zypper --non-interactive install bash ca-certificates curl git gcc gcc-c++ make cmake pipewire wtype wl-clipboard python3 python3-tk libnotify-tools
      [[ "$arch" == x86_64 ]] || run sudo zypper --non-interactive install go
      ;;
    unknown)
      die "No supported package manager found. On a systemd-based GNU/Linux Wayland session, install GNU coreutils, PipeWire, wtype, wl-clipboard, CMake, a C++ compiler, Git, curl, Python 3, and Tk; then rerun with --skip-deps."
      ;;
  esac
}

install_hyprvoice() {
  local arch url tmp actual
  arch=$(uname -m)
  say "Installing Hyprvoice ${HYPRVOICE_VERSION}"
  if [[ "$arch" == x86_64 ]]; then
    url="https://github.com/LeonardoTrapani/hyprvoice/releases/download/${HYPRVOICE_VERSION}/hyprvoice-linux-x86_64"
    tmp=$(mktemp)
    if ((DRY_RUN)); then
      printf '  + download %s\n' "$url"
      printf '  + verify SHA-256 %s\n' "$HYPRVOICE_SHA256"
      rm -f "$tmp"
      return
    fi
    curl -fL --retry 3 -o "$tmp" "$url"
    actual=$(sha256sum "$tmp" | awk '{print $1}')
    [[ "$actual" == "$HYPRVOICE_SHA256" ]] || { rm -f "$tmp"; die "Hyprvoice checksum mismatch."; }
    install -Dm755 "$tmp" "$DATA_HOME/bin/hyprvoice"
    rm -f "$tmp"
  else
    command -v go >/dev/null || die "Go is required to build Hyprvoice on $arch."
    tmp=$(mktemp -d)
    git clone --quiet --depth 1 --branch "$HYPRVOICE_VERSION" https://github.com/LeonardoTrapani/hyprvoice.git "$tmp/source"
    [[ "$(git -C "$tmp/source" rev-parse HEAD)" == "$HYPRVOICE_COMMIT" ]] || die "Unexpected Hyprvoice source revision."
    (cd "$tmp/source" && go build -trimpath -o "$tmp/hyprvoice" .)
    install -Dm755 "$tmp/hyprvoice" "$DATA_HOME/bin/hyprvoice"
    rm -rf "$tmp"
  fi
}

install_whisper() {
  local tmp
  say "Building whisper.cpp ${WHISPER_VERSION} locally"
  if ((DRY_RUN)); then
    printf '  + clone verified tag %s\n' "$WHISPER_VERSION"
    printf '  + build CPU-only whisper-cli\n'
    return
  fi
  tmp=$(mktemp -d)
  git clone --quiet --depth 1 --branch "$WHISPER_VERSION" https://github.com/ggml-org/whisper.cpp.git "$tmp/source"
  [[ "$(git -C "$tmp/source" rev-parse HEAD)" == "$WHISPER_COMMIT" ]] || { rm -rf "$tmp"; die "Unexpected whisper.cpp source revision."; }
  cmake -S "$tmp/source" -B "$tmp/source/build" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF >/dev/null
  cmake --build "$tmp/source/build" --config Release --target whisper-cli -j"$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)"
  install -Dm755 "$tmp/source/build/bin/whisper-cli" "$DATA_HOME/bin/whisper-cli"
  rm -rf "$tmp"
}

install_model() {
  local destination url tmp actual
  destination="$HOME/.local/share/hyprvoice/models/whisper/ggml-base.en.bin"
  url="https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin"
  say "Installing the offline base.en speech model (about 142 MiB)"
  if [[ -f "$destination" ]] && [[ "$(sha256sum "$destination" | awk '{print $1}')" == "$MODEL_SHA256" ]]; then
    printf '  Already installed and verified.\n'
    return
  fi
  [[ ! -e "$destination" ]] || die "A different model already exists at $destination. Move it aside, then rerun the installer."
  if ((DRY_RUN)); then
    printf '  + download %s\n' "$url"
    printf '  + verify SHA-256 %s\n' "$MODEL_SHA256"
    return
  fi
  tmp=$(mktemp)
  curl -fL --retry 3 -o "$tmp" "$url"
  actual=$(sha256sum "$tmp" | awk '{print $1}')
  [[ "$actual" == "$MODEL_SHA256" ]] || { rm -f "$tmp"; die "Speech model checksum mismatch."; }
  install -Dm600 "$tmp" "$destination"
  rm -f "$tmp"
}

backup_once() {
  local path=$1 manifest=$2 backup
  [[ -e "$manifest" ]] && return
  if [[ -e "$path" || -L "$path" ]]; then
    backup="$path.before-${PROJECT}.$(date +%Y%m%d%H%M%S)"
    run cp -a "$path" "$backup"
    ((DRY_RUN)) || printf '%s\n' "$backup" >"$manifest"
  else
    ((DRY_RUN)) || printf '%s\n' '__NONE__' >"$manifest"
  fi
}

record_service_state_and_stop() {
  local enabled_manifest="$PROJECT_CONFIG_HOME/original-service-enabled"
  local active_manifest="$PROJECT_CONFIG_HOME/original-service-active"
  if ((DRY_RUN)); then
    printf '  + record whether the existing hyprvoice.service is enabled and active\n'
    printf '  + stop the existing hyprvoice.service before replacement\n'
    return
  fi
  if [[ ! -e "$enabled_manifest" ]]; then
    systemctl --user is-enabled hyprvoice.service >"$enabled_manifest" 2>/dev/null || printf 'not-found\n' >"$enabled_manifest"
    systemctl --user is-active hyprvoice.service >"$active_manifest" 2>/dev/null || printf 'inactive\n' >"$active_manifest"
  fi
  systemctl --user stop hyprvoice.service >/dev/null 2>&1 || true
}

install_project_files() {
  local real_wtype="" candidate
  say "Installing the private service, clipboard-aware paste, and animated overlay"
  for candidate in /usr/bin/wtype /usr/local/bin/wtype; do
    if [[ -x "$candidate" && "$(readlink -f "$candidate")" != "$(readlink -f "$DATA_HOME/libexec/wtype" 2>/dev/null || true)" ]]; then
      real_wtype=$candidate
      break
    fi
  done
  if [[ -z "$real_wtype" ]]; then
    while IFS= read -r candidate; do
      [[ -x "$candidate" ]] || continue
      [[ "$(readlink -f "$candidate")" == "$(readlink -f "$DATA_HOME/libexec/wtype" 2>/dev/null || true)" ]] && continue
      real_wtype=$candidate
      break
    done < <(type -aP wtype 2>/dev/null | awk '!seen[$0]++')
  fi
  if [[ -z "$real_wtype" && $DRY_RUN -eq 0 ]]; then
    die "wtype was not found after dependency installation."
  fi
  real_wtype=${real_wtype:-/usr/bin/wtype}

  run mkdir -p "$BIN_HOME" "$DATA_HOME/bin" "$DATA_HOME/libexec" "$DATA_HOME/overlay" "$PROJECT_CONFIG_HOME" "$HYPRVOICE_CONFIG_HOME" "$SYSTEMD_HOME"
  backup_once "$BIN_HOME/f5-voice-to-text" "$PROJECT_CONFIG_HOME/original-controller"
  copy_file "$ROOT/bin/f5-voice-to-text" "$BIN_HOME/f5-voice-to-text" 755
  copy_file "$ROOT/bin/f5-vtt-overlay" "$DATA_HOME/bin/f5-vtt-overlay" 755
  copy_file "$ROOT/libexec/wtype" "$DATA_HOME/libexec/wtype" 755
  copy_file "$ROOT/assets/shell.qml" "$DATA_HOME/overlay/shell.qml" 644
  if ((DRY_RUN)); then
    printf '  + link %s -> %s\n' "$DATA_HOME/libexec/wtype.real" "$real_wtype"
  else
    ln -sfn "$real_wtype" "$DATA_HOME/libexec/wtype.real"
  fi

  backup_once "$HYPRVOICE_CONFIG_HOME/config.toml" "$PROJECT_CONFIG_HOME/original-hyprvoice-config"
  copy_file "$ROOT/config/config.toml" "$HYPRVOICE_CONFIG_HOME/config.toml" 600
  record_service_state_and_stop
  backup_once "$SYSTEMD_HOME/hyprvoice.service" "$PROJECT_CONFIG_HOME/original-hyprvoice-service"
  copy_file "$ROOT/systemd/hyprvoice.service" "$SYSTEMD_HOME/hyprvoice.service" 644
}

split_hotkey() {
  HOTKEY_KEY=${HOTKEY##*+}
  if [[ "$HOTKEY" == *+* ]]; then HOTKEY_MODS=${HOTKEY%+*}; else HOTKEY_MODS=""; fi
}

install_hyprland_hotkey() {
  local bind_file="$PROJECT_CONFIG_HOME/hyprland.conf"
  local main_config="$CONFIG_HOME/hypr/hyprland.conf"
  local mods=${HOTKEY_MODS//+/ }
  local hypr_key=$HOTKEY_KEY
  case "$hypr_key" in
    SPACE) hypr_key=SPACE ;;
    ENTER|RETURN) hypr_key=RETURN ;;
    ESC|ESCAPE) hypr_key=ESCAPE ;;
    PAGEUP) hypr_key=PAGE_UP ;;
    PAGEDOWN) hypr_key=PAGE_DOWN ;;
  esac
  if ((DRY_RUN)); then
    printf '  + write Hyprland press/release binding to %s\n' "$bind_file"
    printf '  + add source line to %s\n' "$main_config"
    return
  fi
  mkdir -p "$(dirname "$main_config")"
  cat >"$bind_file" <<EOF
# Managed by f5-voice-to-text. Re-run install.sh to change the hotkey.
bind = $mods, $hypr_key, exec, $BIN_HOME/f5-voice-to-text start
bindr = $mods, $hypr_key, exec, $BIN_HOME/f5-voice-to-text stop
exec-once = systemctl --user import-environment WAYLAND_DISPLAY DISPLAY XDG_RUNTIME_DIR XDG_SESSION_TYPE XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE
exec-once = systemctl --user restart hyprvoice.service
EOF
  local source_line="source = $bind_file"
  touch "$main_config"
  grep -Fqx "$source_line" "$main_config" || printf '\n%s\n' "$source_line" >>"$main_config"
  if command -v hyprctl >/dev/null; then
    hyprctl reload >/dev/null 2>&1 || true
  fi
}

install_sway_hotkey() {
  local bind_file="$PROJECT_CONFIG_HOME/sway.conf"
  local main_config="$CONFIG_HOME/sway/config"
  local combo=""
  local token
  IFS='+' read -r -a mod_parts <<<"$HOTKEY_MODS"
  for token in "${mod_parts[@]}"; do
    case "$token" in SUPER) token=Mod4;; CTRL) token=Ctrl;; ALT) token=Mod1;; SHIFT) token=Shift;; esac
    [[ -n "$token" ]] && combo="${combo:+$combo+}$token"
  done
  local sway_key=$HOTKEY_KEY
  case "$sway_key" in
    SPACE) sway_key=space ;;
    ENTER|RETURN) sway_key=Return ;;
    ESC|ESCAPE) sway_key=Escape ;;
    TAB) sway_key=Tab ;;
    BACKSPACE) sway_key=BackSpace ;;
    DELETE) sway_key=Delete ;;
    INSERT) sway_key=Insert ;;
    HOME) sway_key=Home ;;
    END) sway_key=End ;;
    PAGEUP) sway_key=Prior ;;
    PAGEDOWN) sway_key=Next ;;
    UP) sway_key=Up ;;
    DOWN) sway_key=Down ;;
    LEFT) sway_key=Left ;;
    RIGHT) sway_key=Right ;;
    [A-Z]) sway_key=${sway_key,,} ;;
  esac
  combo="${combo:+$combo+}$sway_key"
  if ((DRY_RUN)); then
    printf '  + write Sway press/release binding to %s\n' "$bind_file"
    printf '  + add include line to %s\n' "$main_config"
    return
  fi
  mkdir -p "$(dirname "$main_config")"
  cat >"$bind_file" <<EOF
# Managed by f5-voice-to-text. Re-run install.sh to change the hotkey.
bindsym $combo exec $BIN_HOME/f5-voice-to-text start
bindsym --release $combo exec $BIN_HOME/f5-voice-to-text stop
exec systemctl --user import-environment WAYLAND_DISPLAY DISPLAY XDG_RUNTIME_DIR XDG_SESSION_TYPE XDG_CURRENT_DESKTOP SWAYSOCK
exec systemctl --user restart hyprvoice.service
EOF
  local include_line="include $bind_file"
  touch "$main_config"
  grep -Fqx "$include_line" "$main_config" || printf '\n%s\n' "$include_line" >>"$main_config"
  if command -v swaymsg >/dev/null; then
    swaymsg reload >/dev/null 2>&1 || true
  fi
}

gnome_binding() {
  local result="" token key
  IFS='+' read -r -a all_parts <<<"$HOTKEY"
  for ((i=0; i<${#all_parts[@]}-1; i++)); do
    token=${all_parts[i]}
    case "$token" in SUPER) token=Super;; CTRL) token=Ctrl;; ALT) token=Alt;; SHIFT) token=Shift;; esac
    result+="<$token>"
  done
  key=${all_parts[-1]}
  case "$key" in
    SPACE) key=space ;;
    ENTER|RETURN) key=Return ;;
    ESC|ESCAPE) key=Escape ;;
    TAB) key=Tab ;;
    BACKSPACE) key=BackSpace ;;
    DELETE) key=Delete ;;
    INSERT) key=Insert ;;
    HOME) key=Home ;;
    END) key=End ;;
    PAGEUP) key=Page_Up ;;
    PAGEDOWN) key=Page_Down ;;
    UP) key=Up ;;
    DOWN) key=Down ;;
    LEFT) key=Left ;;
    RIGHT) key=Right ;;
    [A-Z]) key=${key,,} ;;
  esac
  printf '%s%s' "$result" "$key"
}

install_gnome_hotkey() {
  local path="/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/f5-voice-to-text/"
  local schema="org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$path"
  local binding
  binding=$(gnome_binding)
  if ((DRY_RUN)); then
    printf '  + register GNOME toggle shortcut %s as %s\n' "$HOTKEY" "$binding"
    return
  fi
  command -v gsettings >/dev/null || die "gsettings is required to configure GNOME."
  local existing updated
  existing=$(gsettings get org.gnome.settings-daemon.plugins.media-keys custom-keybindings)
  updated=$(python3 - "$existing" "$path" <<'PY'
import ast, sys
items = ast.literal_eval(sys.argv[1].replace("@as ", ""))
if sys.argv[2] not in items:
    items.append(sys.argv[2])
print(str(items))
PY
)
  gsettings set org.gnome.settings-daemon.plugins.media-keys custom-keybindings "$updated"
  gsettings set "$schema" name "Local voice to text"
  gsettings set "$schema" command "$BIN_HOME/f5-voice-to-text toggle"
  gsettings set "$schema" binding "$binding"
  warn "GNOME exposes toggle shortcuts, not key-release events: press $HOTKEY once to start and again to stop."
}

install_manual_hotkey() {
  local instructions="$PROJECT_CONFIG_HOME/manual-hotkey.txt"
  if ((DRY_RUN)); then
    printf '  + write manual shortcut commands to %s\n' "$instructions"
    return
  fi
  cat >"$instructions" <<EOF
Your desktop blocks portable global-shortcut registration.

In your desktop's Keyboard Shortcuts settings, bind:
  Shortcut: $HOTKEY
  Command:  $BIN_HOME/f5-voice-to-text toggle

Press once to start recording and once to stop. Hyprland and Sway users get
the original hold-to-talk behavior automatically.
EOF
  warn "Automatic shortcut registration is unavailable for this desktop."
  printf 'Open your Keyboard Shortcuts settings and use the command shown in:\n  %s\n' "$instructions"
}

install_hotkey() {
  local desktop=$1
  split_hotkey
  say "Configuring $HOTKEY on $desktop"
  case "$desktop" in
    hyprland) install_hyprland_hotkey ;;
    sway) install_sway_hotkey ;;
    gnome) install_gnome_hotkey ;;
    *) install_manual_hotkey ;;
  esac
  if ((DRY_RUN == 0)); then
    printf '%s\n' "$HOTKEY" >"$PROJECT_CONFIG_HOME/hotkey"
    printf '%s\n' "$desktop" >"$PROJECT_CONFIG_HOME/desktop"
  fi
}

start_service() {
  ((NO_START == 0)) || { say "Service installed but not enabled or started"; return; }
  say "Starting the per-user dictation service"
  if ((DRY_RUN)); then
    printf '  + systemctl --user daemon-reload\n'
    printf '  + systemctl --user enable --now hyprvoice.service\n'
  else
    systemctl --user import-environment WAYLAND_DISPLAY DISPLAY XDG_RUNTIME_DIR XDG_SESSION_TYPE XDG_CURRENT_DESKTOP DBUS_SESSION_BUS_ADDRESS 2>/dev/null || true
    systemctl --user daemon-reload
    systemctl --user enable --now hyprvoice.service
  fi
}

main() {
  [[ $EUID -ne 0 ]] || die "Run this as your normal desktop user, not root. The installer uses sudo only for system packages."
  local desktop
  desktop=$(detect_desktop)
  prompt_hotkey
  if ((DRY_RUN == 0)) && ! systemctl --user show-environment >/dev/null 2>&1; then
    die "A working systemd user session is required. Log into a systemd-based Wayland desktop and try again."
  fi
  say "Plan: offline English dictation, animated recording pulse, shortcut $HOTKEY"
  printf '  Desktop integration: %s\n' "$desktop"
  printf '  User install location: %s\n' "$DATA_HOME"
  ((DRY_RUN)) && warn "Dry run: no files or settings will be changed."

  install_dependencies
  if ((SKIP_DOWNLOADS == 0)); then
    install_hyprvoice
    install_whisper
    install_model
  else
    say "Skipping Hyprvoice, whisper.cpp, and model downloads"
  fi
  install_project_files
  install_hotkey "$desktop"
  start_service

  say "Installed"
  case "$desktop" in
    hyprland|sway) printf 'Hold %s, speak, then release. The first transcription may take a moment.\n' "$HOTKEY" ;;
    gnome) printf 'Press %s to start, speak, then press it again to transcribe.\n' "$HOTKEY" ;;
    *) printf 'Finish the manual shortcut step shown above, then press %s once to start and once to stop.\n' "$HOTKEY" ;;
  esac
  printf 'Run %s/f5-voice-to-text status to check the daemon.\n' "$BIN_HOME"
  printf 'Everything is local; temporary microphone audio is discarded after transcription.\n'
}

main
