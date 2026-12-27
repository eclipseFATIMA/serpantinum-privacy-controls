# Privacy controls for Serpantinum

A reactive privacy control center for [Serpantinum](https://serpantinum.dev): always-ready microphone & camera mute buttons on the top bar, live capture indicators, and a popup for per-app microphone muting.

## Features

- **Always-ready 1-click mute buttons on the top bar:**
  - Click the microphone icon (`󰍬`) to mute/unmute your microphone in one click — it turns red and crossed out (`󰍭`) when muted.
  - Click the camera icon (`󰄀`) to mute/unmute PipeWire camera streams in one click — it turns red and crossed out (`󰗟`) when muted.
  - Both bar buttons can be toggled independently in **Settings → Plugins → Privacy controls** (when turned off, the indicator stays hidden until an app starts capturing).
- **2-click per-app microphone muting:**
  - Click the shield button (`󰒃`) or right-click anywhere on the bar module to open the popup, then click the mic button next to any app to mute or unmute just that program.
  - Shows app name, binary, PID, and capture type (Microphone / Camera / Screen share), plus quick global Mic and Camera mute buttons at the top.
- **Zero background polling:**
  - Uses `Quickshell.Services.Pipewire` reactively to track audio/video nodes and links with zero polling timers.
  - The `exec` permission is only invoked on explicit user actions (disconnecting/restoring PipeWire camera links via `pw-link`, or falling back to `wpctl` if a node audio binding is not ready yet).

## Usage

1. Link or install the plugin:
   ```bash
   serpantinum plugin link .
   ```
2. Drag **Privacy controls: Mic & camera** onto your bar in **Settings → Bar → General → Bar configuration**.
3. Customize bar buttons, monitoring toggles, and notifications in **Settings → Plugins → Privacy controls**.
