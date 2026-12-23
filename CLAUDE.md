# CLAUDE.md

Guidance for working in this repo.

## What this is

Lumen — a macOS (Apple Silicon) menu-bar app that auto-adjusts display brightness
from the ambient light sensor, as a replacement for macOS auto-brightness that
gets stuck. SwiftPM executable, SwiftUI `MenuBarExtra`, no Dock icon
(`LSUIElement`). Single target `Lumen` in `Sources/Lumen`.

## Build / run / install

```bash
swift build -c release          # build
.build/release/Lumen            # run the bare binary (menu bar)
./Scripts/build-app.sh          # package ./Lumen.app
./Scripts/build-app.sh --install  # …and copy to /Applications (needed for login item)
```

```bash
swift test                      # fakes and a virtual clock; no test touches a display
```

The dev loop is: edit → `swift test` → `build-app.sh --install` → `open /Applications/Lumen.app`.
Persisted state lives in `UserDefaults` under `com.denizmaral.Lumen` (keys
`lumen.enabled`, `lumen.profile`, `lumen.bias`, `lumen.mirrorExternal`, `lumen.iconStyle`,
`lumen.showsPercent`).

## Architecture

The control pipeline (`BrightnessController`, `@MainActor @Observable`):

```
ALS lux → AmbientEstimator (log-lux, median + MAD-adaptive Kalman)
        → BrightnessProfile.level (curve + Lift) → + Boost → Glide (critically damped)
        → built-in (DisplayServices)  +  external monitors (DDC/CI, optional)
```

- **One loop:** a control tick (0.4s) reads the sensor, sets the target and moves the
  screen. Frames in between are scheduled only while the screen moves too fast to wait
  for the next tick; `Glide.frameInterval` says when. Plan every due time from the
  previous one, not from now: timers fire late, and the glide would slow down.
- **`mayTouchDisplays`** (on, and no hold) is the condition for every call that reaches a
  display: reads, writes and monitor lookups. New code paths go through it.
- **`lastWritten`** is the last level the screen accepted, or was found at. A live read far from it is a manual
  change: Lumen pauses for 90s.
- **State for the UI:** `status` is computed; `reading` is nil when nothing is live and
  only changes when the difference is worth showing. Keep it that way: 1.3.0 used 5.5 %
  CPU in steady light (conditions in the README), nearly all of it redrawing the
  menu-bar item on every tick.
- Per-profile dynamics are two knobs: `processStd` (estimate speed) and
  `displayTau` (glide smoothness). Don't reintroduce `smoothing`/`maxStep`.
- **Time and hardware are passed in** (`Scheduler`, `Hardware.swift`). `Scheduler.now` is
  monotonic and counts through sleep; don't use `Date()` for logic.
- **Display guard:** while there is a hold (`DisplayGuard`: asleep, locked, lid closed,
  built-in inactive, or settling after any of those or after launch) Lumen makes no
  DisplayServices or DDC calls. The hold arms going *into* sleep and clears only
  after unlock plus a quiet period. Check with `/usr/bin/log show --last 1h --predicate
  'subsystem == "com.denizmaral.Lumen"'` (in zsh, plain `log` is a builtin).

Files are listed in the README's project layout.

## Conventions & gotchas

- **Private APIs** (declared via `@_silgen_name`, IOKit linked in `Package.swift`):
  `IOHIDEventSystemClient` (sensor), `DisplayServices` (built-in brightness),
  `IOAVService` (DDC/CI). Not App Store-safe — Developer ID / personal use only.
  Verified on M5 Pro / macOS 26.5.
- **Pin to the built-in display**, never `CGMainDisplayID()` — DisplayServices
  can't drive third-party monitors, and an external can be the "main" display.
  `builtinDisplayID` is nil when the built-in is inactive; there's no fallback.
- **Externals are write-only** over DDC. Each monitor has its own queue and
  `CoalescingWriter` (I²C blocks for tens of ms): only the latest level is written, and a
  monitor that keeps refusing is left alone until the next lookup. No override detection.
- Brightness is `0...1`; external DDC is `0...100` (VCP `0x10`).
- **Icon styles:** one `IconDrawing` per case of `IconStyle`; the menu bar, the header and the
  picker draw the same one. They show the room light (`Shine`), not the screen; only the
  capsule shows the screen. Images are cached per look, so keep `steps` small.

## Releasing

Bump `CFBundleShortVersionString` **and** `CFBundleVersion` in `bundle/Info.plist`, write
`ReleaseNotes/X.Y.Z.md`, commit "Bump version to X.Y.Z" to `main`, push, then run
`./Scripts/release.sh` (`--dry-run` first). It is the only way to release: installed copies update from the `appcast.xml` it attaches (Sparkle), and
accept only updates signed with the EdDSA key in the login keychain (account
`com.denizmaral.Lumen`). Without that key no installed copy can be updated again.
Updates are on by default (`SUAutomaticallyUpdate`): a release installs itself on every such
copy within about a day or at its next launch, so run the app on the built-in panel first.
