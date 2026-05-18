# MouseSpotlight

Double-tap right ⌘ and watch the mouse cursor come alive with animated red rings!

## Features

- Double-tap **Right ⌘** to flash an animated spotlight around the cursor
- Five concentric red rings animate inward toward the cursor position and fade out
- Works across all Spaces and displays
- Lives in the menu bar only — no Dock icon
- No relaunch needed after granting Accessibility permission

## Requirements

- macOS 13.0 or later
- `swiftc` (comes with Xcode Command Line Tools)
- Accessibility permission (prompted on first launch)

## Build

```bash
./build.sh
```

This compiles `MouseSpotlight.swift` and packages it as `MouseSpotlight.app`.

Alternatively, compile the binary directly:

```bash
swiftc -O -o MouseSpotlight MouseSpotlight.swift -framework Cocoa
```

## Run

```bash
open MouseSpotlight.app
```

On first launch macOS will prompt for **Accessibility** permission for `MouseSpotlight` (not Terminal). Grant it in:

> System Settings → Privacy & Security → Accessibility

Then run `open MouseSpotlight.app` again. No relaunch is required after toggling the permission.

## Usage

| Action | Effect |
|---|---|
| Double-tap **Right ⌘** | Flash animated rings around the cursor |
| Click status-bar icon | Open menu |
| Menu → Quit | Exit the app |

## Project Structure

```
MouseSpotlight.swift   # All application logic (single-file)
Info.plist             # App bundle metadata
build.sh               # Build + package script
MouseSpotlight         # Compiled binary (generated)
MouseSpotlight.app/    # App bundle (generated)
```

## How It Works

1. A `CGEventTap` listens for `flagsChanged` events at the HID level.
2. Two right-⌘ presses within 400 ms trigger the animation.
3. A full-screen, borderless, click-through `NSWindow` (`.screenSaver` level) is placed over the active display.
4. Five `CAShapeLayer` rings animate with `CAAnimationGroup` — each ring shrinks (`transform.scale` 1 → 0) and fades (`opacity` 0 → 0.88 → 0) with staggered start times.
5. The overlay window is removed after the animation completes.
