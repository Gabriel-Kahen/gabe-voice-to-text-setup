# F5 Voice to Text for Linux

Hold a shortcut, speak, and release. Your words are transcribed locally and pasted into the focused app while a blue pulse shows that recording is active.

![Recording indicator](docs/overlay-preview.svg)

This packages my setup with [Hyprvoice](https://github.com/LeonardoTrapani/hyprvoice), [whisper.cpp](https://github.com/ggml-org/whisper.cpp), PipeWire, and the offline English `base.en` model.

## Install

```bash
git clone https://github.com/Gabriel-Kahen/gabe-voice-to-text-setup.git
cd gabe-voice-to-text-setup
./install.sh
```

The installer prompts for a shortcut; `F5` is the default. It supports Arch-based distributions, Debian/Ubuntu, Fedora, and openSUSE on systemd-based Wayland sessions. The first install downloads about 155 MB and builds whisper.cpp.

On another GNU/Linux distribution, install the dependencies yourself and run `./install.sh --skip-deps`.

## Use

| Desktop | Behavior |
|---|---|
| Hyprland or Sway | Hold the shortcut, speak, release |
| GNOME | Press once to start, again to stop |
| Other Wayland desktops | Add the printed command in Keyboard Shortcuts |

Hyprland and Sway get automatic press/release bindings. Quickshell provides the native transparent pulse; an included Tk fallback covers other desktops. X11-only sessions are not supported.

## Privacy

- Transcription is local; no cloud account or API key is used.
- Temporary microphone audio is permission-restricted and deleted after transcription.
- Service logs are suppressed because Hyprvoice normally logs completed transcripts.
- The transcript briefly enters the Wayland clipboard for pasting. A preferred previous clipboard value is then restored when possible.

Existing Hyprvoice configuration and service files are backed up and restored on uninstall.

## Troubleshooting

```bash
f5-voice-to-text status
systemctl --user status hyprvoice.service
wpctl status
```

If text reaches the clipboard but is not pasted, the compositor may block `wtype`; paste manually or run:

```bash
~/.local/share/f5-voice-to-text/bin/hyprvoice configure
```

## Uninstall

```bash
./uninstall.sh
```

This removes the integration and private binaries, restores replaced configuration, and keeps the shared speech model.

MIT licensed. Hyprvoice and whisper.cpp retain their own licenses.
