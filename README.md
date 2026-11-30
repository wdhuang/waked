# waked

A minimal, native macOS menu bar utility that keeps a closed-lid MacBook awake on AC power—even after unplugging an external display—and automatically restores normal sleep on battery.

- **No `root` / `sudo`** (never touches global `pmset disablesleep`)
- **Zero dependencies** (pure Swift, AppKit, IOKit, CoreGraphics, ServiceManagement)
- **Zero background polling** (event-driven IOKit callbacks; live timer only ticks while the menu is open)
- **Safe by default** (unplugging AC power immediately releases assertions so your MacBook sleeps normally in a bag)

## Why waked?

macOS's *"Prevent automatic sleeping on power adapter when the display is off"* (`pmset -c sleep 0`) only prevents **Idle Sleep**. When a MacBook lid is closed (`AppleClamshellState = Yes`), macOS requires **both AC power and an external display** to stay awake. Unplugging your USB-C monitor immediately triggers **`Clamshell Sleep`**—even while still plugged into power.

`waked` holds an IOKit `PreventSystemSleep` assertion (the same mechanism behind `caffeinate -s`) strictly while on AC power. Unplugging your monitor drops the system into `DarkWake` instead of full sleep so builds, SSH sessions, and background tasks keep running; unplugging power immediately releases the assertion.

## Usage

- **Left-click** the menu bar icon to toggle protection on/off.
- **Right-click** (or `Ctrl + Click`) to open the native menu:

```text
● Active · AC 90W · Closed · No Display
  Up 01:12:30 · PreventSystemSleep
──────────────────────────────────────
✓ Keep Awake on AC
  Duration: Indefinite ▸        (Indefinite / 30 min / 1 hour / 2 hours)
──────────────────────────────────────
✓ Allow Display Sleep
  Launch at Login
──────────────────────────────────────
  Copy pmset Check
  Quit waked                    ⌘Q
```

### Menu Bar Icons

| Icon | State | Meaning |
| :--- | :--- | :--- |
| `bolt.fill` | **Active** | Enabled on AC power; holding `PreventSystemSleep` |
| `bolt.slash` | **Standby** | Enabled, but on battery power; assertions released for normal sleep |
| `moon.zzz` | **Off** | Disabled |

## Requirements

- macOS 13.0 (Ventura) or later
- Swift 5.9+ (Xcode or Command Line Tools) to build from source

## Build & Install

```bash
git clone https://github.com/wdhuang/waked.git
cd waked

# Run unit tests
swift test

# Build dist/waked.app
./scripts/build-app.sh

# Build a universal binary (Apple Silicon + Intel)
./scripts/build-app.sh --universal

# Build and install to /Applications (recommended for Launch at Login)
./scripts/build-app.sh --install
open /Applications/waked.app
```

> **Note on Gatekeeper:** Release binaries signed ad-hoc (without an Apple Developer ID) may trigger a Gatekeeper warning when downloaded from GitHub Releases. Building from source avoids this, or you can clear the quarantine attribute with `xattr -cr /Applications/waked.app`.

## Verify Active Assertion

While `waked` is active on AC power, verify the live IOKit assertion in Terminal (or click **Copy pmset Check** in the menu):

```bash
pmset -g assertions | grep -E "PreventSystemSleep|PreventUserIdleDisplaySleep|waked"
```

## License

[MIT](LICENSE) © 2026 [wdhuang](https://github.com/wdhuang)
