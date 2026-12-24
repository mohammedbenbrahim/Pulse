# Pulse Monitor

Pulse is a native macOS 14+ menu bar system monitor written in SwiftUI and AppKit. It has no Dock window, presents a dark glass popover, and keeps collection on the main actor while telemetry is sampled once per second only while the popover is visible.

## Run in Xcode

1. Open `Package.swift` in Xcode 15 or newer on an Apple Silicon Mac.
2. Select the `PulseMonitor` executable scheme and run it. The icon appears in the menu bar; there is no Dock icon.
3. If converting the package to an Application target, set `LSUIElement` to `YES` in the target `Info.plist`, set `ENABLE_APP_SANDBOX` to `NO`, and use the `Resources/Info.plist` values as a starting point.

The package has no third-party dependencies and does not require root access. CPU, memory, network, process discovery, and filesystem capacity collection use public macOS APIs. Thermal/GPU and disk-throughput fields use safe zero/fallback values until host-specific IOKit/IOReport providers are added; the UI remains functional when a sensor is unavailable.

## Install for a client

The temporary installer is [Pulse.dmg](dist/Pulse.dmg).

1. Download `Pulse.dmg` and double-click it.
2. Drag `Pulse.app` into the Mac's `Applications` folder.
3. Open `Pulse` from `Applications`. If macOS shows a security warning, Control-click `Pulse`, choose **Open**, and confirm.
4. Pulse runs in the menu bar. Click the waveform icon to open the controls; it does not show a normal Dock window.

After installing, the downloaded DMG can be moved to the Trash. The DMG is included here temporarily for client testing; a signed release or GitHub Release asset should replace it for distribution.

## Layout

- `App/` — menu bar status item and transient popover lifecycle
- `Models/` — readings, process rows, tabs, and 60-sample history helpers
- `Services/` — CPU, thermal, memory, network, disk, and process collection
- `Views/` — shared glass cards/charts and CPU, memory, network, disk, and overview screens
