# F5 Voice to Text for Linux

Hold a shortcut, speak, and release. Your words are transcribed locally and pasted into the focused app, with a small animated blue pulse marking the recording gesture.

![Animated preview of the recording pulse](docs/overlay-preview.svg)

This packages the setup I use every day, without hard-coded usernames or machine paths:

- [Hyprvoice](https://github.com/LeonardoTrapani/hyprvoice) 1.0.2
- [whisper.cpp](https://github.com/ggml-org/whisper.cpp) 1.9.1
- the English `base.en` model, running fully on your computer
- 16 kHz mono PipeWire recording
- clipboard-aware paste that restores a preferred representation of what you had copied
- an animated top-center recording indicator
- a private per-user service that does not save dictated text to the journal

## Install

The installer asks you to choose a hotkey. `F5` is suggested, but `SUPER+V`, `CTRL+ALT+SPACE`, and similar combinations work too.

```bash
git clone https://github.com/Gabriel-Kahen/gabe-voice-to-text-setup.git
cd gabe-voice-to-text-setup
./install.sh
```

The first installation downloads about 155 MB and builds whisper.cpp on your computer. On a typical desktop that takes a few minutes. Run the installer as your normal desktop user; it asks for `sudo` only when installing operating-system packages.

Then place the cursor in any text field, hold your shortcut, speak, and release. Very short accidental presses are cancelled automatically.

## Desktop compatibility

Linux desktops deliberately restrict global shortcuts, so the installer uses the desktop's own supported mechanism instead of pretending one unsafe method works everywhere.

| Desktop/session | Shortcut behavior | Automatic setup | Text insertion |
|---|---|---:|---|
| Hyprland on Wayland | Hold to talk | Yes | Paste + clipboard restore |
| Sway on Wayland | Hold to talk | Yes | Paste + clipboard restore |
| GNOME on Wayland | Press once to start, again to stop | Yes | Automatic paste where `wtype` is supported; clipboard-only fallback otherwise |
| Other Wayland desktops | Press once to start, again to stop | One short manual shortcut step | Depends on compositor virtual-keyboard support |

The exact transparent layer-shell pulse is used when [Quickshell](https://quickshell.org/) is installed. Other systems use an included Python/Tk fallback with a similar size, color, position, and rhythm through XWayland. The fallback may appear below a fullscreen window on desktops that forbid always-on-top overlays.

Hyprvoice is designed for Wayland. X11-only sessions are not claimed as supported by this project.

## Supported distributions

Package installation is built in for these distributions when using a systemd-based Wayland session:

- Arch Linux, CachyOS, and Manjaro (`pacman`)
- Debian and Ubuntu (`apt`)
- Fedora (`dnf`)
- openSUSE (`zypper`)

On another systemd-based GNU/Linux distribution, install Bash, GNU coreutils, PipeWire tools, `wtype`, `wl-clipboard`, Git, curl, CMake, a C++ compiler, Python 3, and Tk. Then run:

```bash
./install.sh --skip-deps
```

The upstream Hyprvoice release provides an x86-64 binary. On other CPU architectures, the installer verifies the matching source tag and builds it with Go 1.24.5 or a Go installation that can automatically fetch that toolchain.

## What the installer changes

Everything except operating-system packages is installed for your user:

```text
~/.local/bin/f5-voice-to-text
~/.local/share/f5-voice-to-text/bin/hyprvoice
~/.local/share/f5-voice-to-text/bin/whisper-cli
~/.local/share/hyprvoice/models/whisper/ggml-base.en.bin
~/.local/share/f5-voice-to-text/
~/.config/hyprvoice/config.toml
~/.config/f5-voice-to-text/
~/.config/systemd/user/hyprvoice.service
```

Existing Hyprvoice configuration, service, and same-named controller files are timestamped before replacement and restored on uninstall. Re-running the installer is safe and lets you choose a new shortcut.

Useful options:

```bash
./install.sh --dry-run --hotkey F5
./install.sh --hotkey SUPER+V
./install.sh --no-start
```

## Privacy

Speech recognition is offline. Hyprvoice records microphone audio into a permission-restricted temporary WAV file, invokes the local whisper.cpp process, and deletes the file after transcription. No API key or cloud account is used.

Hyprvoice normally writes completed transcripts to its standard logs. The included service intentionally sends both standard output and standard error to `/dev/null`, keeping dictated text out of the systemd journal. To troubleshoot, stop the service temporarily and run `~/.local/share/f5-voice-to-text/bin/hyprvoice serve` in a terminal—but remember that this displays transcribed text.

The model is downloaded from the official whisper.cpp model repository, and the installer verifies its SHA-256 checksum. Hyprvoice's release binary and both source tags are pinned and verified too.

For paste compatibility, the transcript briefly becomes the Wayland clipboard selection. Clipboard managers and applications allowed to inspect the clipboard can observe it during that interval. The wrapper restores one preferred prior representation (UTF-8 text, plain text, PNG, a file list, or the first advertised type) and does not overwrite a different clipboard value copied during the paste. A clipboard offering several simultaneous MIME representations may be restored with only one of them.

## Troubleshooting

Check whether the daemon is reachable:

```bash
f5-voice-to-text status
systemctl --user status hyprvoice.service
```

If audio is missing, confirm WirePlumber sees your microphone, then make a short test recording:

```bash
wpctl status
pw-record /tmp/microphone-test.wav
```

If the words reach your clipboard but are not pasted, your compositor may block `wtype`. Add `ydotool` using the Hyprvoice configuration menu, or paste with `Ctrl+V` after dictation:

```bash
~/.local/share/f5-voice-to-text/bin/hyprvoice configure
```

If the blue pulse is absent, install Quickshell for the native Wayland overlay or ensure Python's Tk package and XWayland are available.

## Uninstall

```bash
./uninstall.sh
```

Uninstall removes this project's private Hyprvoice and whisper.cpp binaries, service, overlay, command, and shortcut entries, then restores any Hyprvoice configuration and service files that existed before installation. It keeps the shared speech model in case another workflow uses it.

## Development

Run the lightweight checks without installing anything:

```bash
./tests/test.sh
```

The project is MIT licensed. Hyprvoice and whisper.cpp are separate upstream projects with their own licenses.
