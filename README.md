# TrackShot

**TrackShot** is a lightweight, native macOS utility that turns your MacBook trackpad into a global 3-finger (or 4-finger) letter-drawing shortcut pad—no camera, no microphone, no cloud, and no AI models.

Draw any of **16 clean single-stroke letters** (`B`, `C`, `D`, `G`, `J`, `L`, `M`, `N`, `O`, `P`, `R`, `S`, `U`, `V`, `W`, `Z`) anywhere on your trackpad to trigger:

- **Full-Screen Screenshot** (native macOS `screencapture`)
- **Region Screenshot** (native macOS `screencapture -i` crosshair)
- **Open Application** (Safari, Notes, Terminal, Calculator, etc.)
- **Keyboard Shortcut** (e.g. `cmd+space`, `cmd+shift+4`, `cmd+c`)
- **Open URL**

## How It Works

1. **Draw-First Personal Training:** Pick any of the 16 natural unistroke letters, draw it once on your trackpad with 3 (or 4) fingers, and assign an action. TrackShot matches directly against *your* personal stroke using a rotation-tolerant (±24°) `$1` unistroke recognizer.
2. **Zero-Interference Design:** Single-finger cursor movement, two-finger scrolling, and linear 3-finger horizontal Space swipes are ignored in a single fast check. When the preview window is closed, background UI dispatch is paused for near-zero idle CPU usage.
3. **Zero Mic / Camera / Input Monitoring:** Reads global raw multitouch finger coordinates from Apple's built-in `MultitouchSupport.framework` (the same mechanism used by open-source tools like MiddleClick).
   - *Note:* Because `MultitouchSupport.framework` is a private Apple framework, TrackShot is distributed directly via GitHub/DMG (not the Mac App Store). If 3-finger Mission Control conflicts with your drawings, switch to **4 Fingers** in the TrackShot window.

## Requirements

- Apple Silicon Mac (tested on MacBook Air M2, macOS 14+)
- Built with pure Swift & SwiftUI — zero third-party dependencies

## Build From Source

```bash
# Run automated unit tests
swift test

# Build Release TrackShot.app and TrackShot.dmg
./scripts/build_app.sh
./scripts/build_dmg.sh

# Launch
open dist/TrackShot.app
```

## License

MIT License. See [LICENSE](LICENSE).
