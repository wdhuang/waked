# waked

Minimal native macOS menu bar utility that prevents clamshell sleep when on AC power (even after unplugging an external display) and automatically releases assertions when switching to battery power.

## Architecture

- `Sources/WakedCore/`: Pure Swift state machine, models, and status formatters (no AppKit/IOKit dependency, fully unit-tested).
- `Sources/waked/`: AppKit menu bar app (`NSStatusItem` with left-click toggle, right-click native `NSMenu`), event-driven IOKit power/clamshell/display monitor (`PowerMonitor`), IOKit assertion manager (`SleepAssertionManager`), and `SMAppService` launch-at-login wrapper.
- `Tests/WakedCoreTests/`: Unit tests for state transitions, timer expiration, and formatting.
- `scripts/build-app.sh`: Builds release binary and packages `dist/waked.app`.

## Commands

```bash
swift test
./scripts/build-app.sh
./scripts/build-app.sh --install
```

## Key Design Constraints

- No root / `sudo` / `pmset disablesleep`: relies strictly on `kIOPMAssertionTypePreventSystemSleep` (`PreventSystemSleep`) and optional `kIOPMAssertionTypePreventUserIdleDisplaySleep`.
- Battery mode is intentionally out of scope for v1: switching to battery always releases assertions and enters `.standbyOnBattery` for thermal/battery safety.
- Event-driven monitoring (`IOPSNotificationCreateRunLoopSource`, `IOServiceAddInterestNotification` on `IOPMrootDomain`, `CGDisplayRegisterReconfigurationCallback`) — avoid polling timers.
