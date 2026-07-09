# Security and privacy

## Reporting a vulnerability

Please use GitHub's private vulnerability reporting for this repository. Do not include recordings, transcripts, API keys, or personal clipboard contents in a public issue.

## Design choices

- Downloads are pinned and checked against known revisions or SHA-256 hashes.
- Speech recognition is local and uses no API key.
- The service runs as the logged-in user and uses a restrictive umask.
- Service output is discarded because upstream logs can contain complete transcripts.
- One preferred clipboard representation is restored after the transcript is pasted, unless the user copied something new in the meantime.
- The installer never runs as root; only the distribution package command uses `sudo`.

Global shortcuts and synthetic keyboard input are security-sensitive desktop features. This project uses native Hyprland, Sway, or GNOME shortcut configuration and does not ask users to weaken compositor security.

The transcript briefly becomes the Wayland clipboard selection so it can be pasted as one operation. Clipboard managers and other authorized clients may observe it. Multi-format clipboard selections are restored using one preferred MIME representation, not every representation originally offered.
