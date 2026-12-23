<p align="center">
  <img src="docs/icon.png" width="128" alt="">
</p>

<h1 align="center">Lumen</h1>

<p align="center">
  Your Mac's brightness, following the light in the room.<br>
  A small menu-bar app for Apple Silicon Macs with macOS 14 or later.
</p>

<p align="center">
  <a href="https://github.com/denizmaral/Lumen/releases/latest"><b>Download</b></a> ·
  <a href="#install">Install</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="LICENSE">MIT license</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/window-dark.png">
    <img src="docs/window-light.png" width="312" alt="Lumen's window: brightness and room light, the curve of the profile, three profiles, Lift, Boost and the settings">
  </picture>
</p>

I built Lumen because the automatic brightness of macOS kept getting stuck on my Mac: the
room went from bright to dark, and the screen didn't follow. Lumen reads the light sensor
itself and moves the screen smoothly to the right brightness.

## What it does

- **Three profiles** for different ways to work, each with its own curve from room light to
  brightness.
- **Lift** makes a profile up to 20 % brighter or darker, for good.
- **Boost** adds 20 % for a while and fades out over 20 minutes.
- **External monitors** can follow along, if they support DDC/CI.
- **Your hand comes first.** Change the brightness yourself and Lumen pauses for 90 seconds.
  **Resume** ends the pause early.
- **Light on energy.** In steady light it uses about 0.1 % of one CPU core
  ([how this was measured](#how-it-works)).
- **Updates itself** when you aren't using it. You can turn that off.

| Profile | For |
|---|---|
| **Adaptive** | All day. Uses nearly the full range and reacts quickly. |
| **Sensitive Eyes** | A softer range and changes so slow that you hardly notice them. |
| **Coder / Focus** | Dim and steady, with as little distraction as possible. |

## An icon that shows the light

Choose one of seven styles. Hold the pointer over a style to try it in the menu bar.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/icons-dark.png">
    <img src="docs/icons-light.png" width="700" alt="The seven icon styles changing from dark to bright: Sun, Sky, Sunrise, Orb, Moon and sun, Dial, Capsule">
  </picture>
</p>

Six of them follow the light in the room; **Capsule** shows the brightness of the screen as a
number, which you can also show next to the others. A hollow or grey icon means that Lumen is
paused, a dimmed one that it is off, and a small arrow that an update is waiting.

## Install

1. Download `Lumen-….zip` from the [latest release](https://github.com/denizmaral/Lumen/releases/latest),
   unzip it and move **Lumen** to your Applications folder.
2. Open it. Lumen is not notarized by Apple, so macOS blocks the first launch. Allow it under
   **System Settings → Privacy & Security → Open Anyway**.
3. Turn off **System Settings → Displays → Automatically adjust brightness**, so that the two
   don't work against each other.
4. Click the icon in the menu bar, switch Lumen on and choose a profile. **Start at login** is
   there too.

Lumen has no Dock icon; you find it in the menu bar.

### Good to know

Apple offers no public way to read the light sensor or to set the brightness. Lumen therefore
uses private parts of macOS (`IOHIDEventSystemClient`, `DisplayServices` and `IOAVService`).
That is why it can't be in the App Store, and a future version of macOS could break it. It was
developed and tested on an M5 Pro.

Lumen connects to the internet only for updates: it looks for them on GitHub when it starts
and once a day, and downloads them from there. They are installed only if their signature
matches.

## How it works

```
light sensor ─► estimate of the room light ─► curve of the profile ─► + Lift, + Boost ─► smooth glide ─┬─► built-in display
                                                                                                       └─► external monitors
```

- **Room light:** a Kalman filter on the logarithm of the light level. It takes the median of
  the last readings, so a short flash doesn't count, and measures the sensor's noise as it
  goes: it trusts a quiet sensor and smooths a noisy one.
- **Moving the screen:** a critically damped glide, which eases to the target without going
  past it. It draws up to 60 frames a second while the screen moves fast and fewer when it
  moves slowly.
- **Energy:** the menu bar is redrawn only when the shown value changes. Measured on an M5 Pro
  in a dark room at a steady 10 lux, Coder profile, 40 seconds each: 0.1 % of one CPU core,
  against 5.5 % for version 1.3.0.
- **Built-in display:** through `DisplayServices`, whichever display is the main one.
- **External monitors:** DDC/CI over `IOAVService`, as in MonitorControl and `m1ddc`. Lumen
  only writes to them, so it doesn't notice when you change their brightness by hand.
- **Sleep and lock:** Lumen leaves the displays alone while the Mac sleeps or wakes up, the
  screen is locked or the lid is closed.

## Build it yourself

You need Xcode. Then:

```bash
swift test                        # doesn't touch a display
./Scripts/build-app.sh --install  # builds Lumen.app and copies it to /Applications
open /Applications/Lumen.app
```

The profiles are in `BrightnessProfile.swift`: a curve (`floor`, `ceiling`, `gamma`,
`luxAtCeiling`), how fast the estimate follows the light (`processStd`) and how gently the
screen does (`displayTau`).

<details>
<summary>Project layout</summary>

| File | Role |
|------|------|
| `BrightnessController.swift` | The control loop: target, pause after manual changes, Lift, Boost, holds, mirroring |
| `AmbientEstimator.swift` | Room light from noisy sensor reads |
| `BrightnessProfile.swift` | The profiles: curve and dynamics |
| `Glide.swift` | The screen's motion toward the target, and when the next frame is due |
| `Reading.swift` | The live values as the UI shows them |
| `Scheduler.swift` | Clock and timers, replaceable in tests |
| `Hardware.swift` | What the loop needs from the sensor and the displays, replaceable in tests |
| `AmbientLightSensor.swift` | Reads the light sensor |
| `DisplayBrightness.swift` | Reads and sets the built-in display |
| `ExternalDisplay.swift`, `CoalescingWriter.swift` | Writes to external monitors, only the latest level, with retries |
| `DisplayGuard.swift` | Keeps Lumen off the displays during sleep, wake, lock and with the lid closed |
| `LoginItem.swift` | "Start at login" |
| `Updater.swift`, `DeferredInstall.swift` | Updates through Sparkle, installed at a quiet moment |
| `LumenApp.swift` | The app and its menu-bar item |
| `MenuBarIcon.swift`, `IconDrawings.swift`, `MenuBarSettings.swift` | The menu-bar icon, its styles and the choice |
| `CurveView.swift`, `MenuView.swift` | The curve and the window |
| `Scripts/build-app.sh` | Packages `Lumen.app` |
| `Scripts/release.sh` | Builds, signs and publishes a release |
| `bundle/Info.plist` | Version, update feed and public key |

</details>

## License

[MIT](LICENSE). Updates use [Sparkle](https://sparkle-project.org), which has its own
[license](https://github.com/sparkle-project/Sparkle/blob/2.x/LICENSE); a copy is inside the
app.
