# MurmurationSaver

A macOS Screen Saver plugin that simulates several collective-motion styles:

- `Flocking`
- `Swarming`
- `Schooling`
- `Murmuration`
- `Predator Panic`
- `Vortex Ring`
- `Split/Merge`

The simulation uses a boids-style system with per-mode weights for separation, alignment, cohesion, wandering noise, and center bias.
Each mode now also supports persistent per-mode intensity tuning (`Flow`, `Chaos`, `Special`) from the options sheet.

## Project Setup (Xcode)

Open [MurmurationSaver.xcodeproj](/Users/rossitter/Development/projects/personal/codex%20one/MurmurationSaver.xcodeproj) in Xcode and build the `MurmurationSaver` target.

Source files:

- [MurmurationSaver/MurmurationSaverView.swift](/Users/rossitter/Development/projects/personal/codex%20one/MurmurationSaver/MurmurationSaverView.swift)
- [MurmurationSaver/Info.plist](/Users/rossitter/Development/projects/personal/codex%20one/MurmurationSaver/Info.plist)

Optional command-line build:

```bash
xcodebuild -project MurmurationSaver.xcodeproj -target MurmurationSaver -configuration Debug build
```

## Install

After building, install the `.saver` bundle:

```bash
cp -R ~/Library/Developer/Xcode/DerivedData/*/Build/Products/Debug/MurmurationSaver.saver ~/Library/Screen\ Savers/
```

Then open System Settings -> Screen Saver and select `MurmurationSaver`.

## Notes

- Use the screen saver options sheet to choose behavior mode and boid count.
- Options sheet tuning:
  - `Flow`: strengthens alignment/cohesion-style movement for the selected mode.
  - `Chaos`: increases separation/wander energy for the selected mode.
  - `Special`: boosts mode-specific effects (predator pressure, vortex swirl, split/merge pull).
  - `Camera`: controls cinematic drift/zoom intensity.
- Preview mode automatically reduces particle count for smoother System Settings previews.
- Runtime keyboard controls:
  - `M` / `N`: next/previous mode
  - `+` / `-`: increase/decrease boid count
  - `[` / `]`: decrease/increase camera cinematic intensity
  - `R`: reseed boids
  - `D`: toggle debug HUD
