# waked

Native macOS menu bar utility preventing clamshell sleep on AC power and releasing assertions on battery. User-facing build/usage docs live in [README.md](README.md).

## Architecture

- `Sources/WakedCore/`: Pure Swift state machine, models, and status formatters (no AppKit/IOKit dependency, unit-tested in `Tests/WakedCoreTests/`).
- `Sources/waked/`: AppKit menu bar (`NSStatusItem` left-click toggle, right-click `NSMenu`), `PowerMonitor`, `SleepAssertionManager`, `LaunchAtLoginManager` (`SMAppService`).
- `scripts/build-app.sh` / `scripts/notarize.sh`: Release packaging (`dist/waked.app`), signing, and notarization.

## Distribution & Release

```bash
swift test
SIGN_IDENTITY="Developer ID Application: …" ./scripts/build-app.sh --universal
NOTARY_PROFILE=<profile> ./scripts/notarize.sh dist/waked.app dist/waked.zip
```

`.github/workflows/release.yml` runs on `v*` tag push (tests → temp keychain cert → universal build & hardened-runtime sign → notarize & staple → `spctl` verify → GitHub Release `waked-<tag>-universal.zip` with SHA-256).
1. Bump `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist` (workflow fails if tag ≠ `v<CFBundleShortVersionString>` or release exists).
2. Commit, then `git tag vX.Y.Z && git push origin vX.Y.Z`. (`workflow_dispatch` runs the full pipeline as a dry-run artifact without creating a release.)
3. Required secrets: `DEVELOPER_ID_P12_BASE64`, `DEVELOPER_ID_P12_PASSWORD`, `NOTARY_KEY_P8`, `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID`.

## Constraints

- **No root / `sudo` / `pmset disablesleep`**: strictly `kIOPMAssertionTypePreventSystemSleep` and optional `kIOPMAssertionTypePreventUserIdleDisplaySleep`.
- **Battery out of scope for v1**: switching to battery always releases assertions and enters `.standbyOnBattery` for thermal/battery safety.
- **Event-driven only**: `IOPSNotificationCreateRunLoopSource`, `IOServiceAddInterestNotification` (`IOPMrootDomain`), `CGDisplayRegisterReconfigurationCallback` — no polling timers.
