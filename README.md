# Privacy controls for Serpantinum

A reactive privacy control center for [Serpantinum](https://serpantinum.dev): always-ready microphone & camera mute buttons on the top bar, live capture indicators, and a popup for per-app microphone muting.

## Features

- **Always-ready 1-click mute buttons on the top bar:**
  - Click the microphone icon (`󰍬`) to mute/unmute your default microphone (including virtual noise-suppression sources via `wpctl` readback) — the icon turns red and crossed out (`󰍭`) when muted.
  - On machines with a camera, click the camera icon (`󰄀`) to disconnect/restore PipeWire camera links via `pw-link` (verifying links are actually gone; detects apps opening `/dev/video*` directly via `inotify` and reports honestly when direct V4L2 access cannot be blocked).
  - Both bar buttons can be toggled independently in **Settings → Plugins → Privacy controls**.
- **2-click per-app microphone muting:**
  - Click the shield button (`󰒃`) or right-click anywhere on the bar module to open the popup, then click the mic button next to any app to mute or unmute just that stream.
  - Reflects the actual mute state of the microphone source each app is linked to, and distinguishes active recording streams from idle/unlinked ones.
- **Zero polling:**
  - Uses `Quickshell.Services.Pipewire` reactively for audio/video nodes and links, and an `inotify` watcher (`camera_watch.py`) for direct `/dev/video*` access.
  - The `exec` permission is strictly checked before running `camera_watch.py`, `pw-link`, or `wpctl`.

## Usage

1. Link or install the plugin:
   ```bash
   serpantinum plugin link .
   ```
2. Drag **Privacy controls: Mic & camera** onto your bar in **Settings → Bar → General → Bar configuration**.
3. Customize bar buttons, monitoring toggles, and notifications in **Settings → Plugins → Privacy controls**.
