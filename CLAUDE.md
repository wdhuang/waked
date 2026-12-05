# waked

Native macOS menu bar utility preventing clamshell sleep on AC power and releasing assertions on battery. User-facing build/usage docs live in [README.md](README.md).

## Architecture

- `Sources/WakedCore/`: Pure Swift state machine, models, and status formatters (no AppKit/IOKit dependency, unit-tested in `Tests/WakedCoreTests/`).
- `Sources/waked/`: AppKit menu bar (`NSStatusItem` left-click toggle, right-click `NSMenu`), `PowerMonitor`, `SleepAssertionManager`, `LaunchAtLoginManager` (`SMAppService`).
- `scripts/build-app.sh` / `scripts/notarize.sh`: Release packaging (`dist/waked.app`), signing, and notarization.

## Verify

Judge per change whether to verify and how: run what would catch this change breaking, skip what can't. A change nothing builds or runs (e.g. docs) needs only a re-read of the diff. What each check covers:

- `swift test` (~2s warm, ~14s cold): `WakedCore` unit tests, plus a compile of the untested AppKit target `Sources/waked`. One test: `swift test --filter WakedStateMachineTests/testStatusFormatting`. A filter that matches nothing still exits 0 (`warning: No matching test cases were run`), so check for `Executed 1 test`.
- The `.github/workflows/ci.yml` gate (~25s cold): `swift test && ./scripts/build-app.sh --universal && codesign --verify --deep --strict dist/waked.app && plutil -lint dist/waked.app/Contents/Info.plist && test -f dist/waked.app/Contents/Resources/AppIcon.icns`. Adds the universal build, `Resources/` bundling, signing and Info.plist checks. It doesn't exercise the workflow files themselves; keep this line in sync with `ci.yml`.
- Baseline (2026-12-04, `24d8e97`): all of the above passes, 4/4 tests. Without `SIGN_IDENTITY` the bundle is signed ad-hoc.
- Not verification, don't run: `scripts/notarize.sh` / `release.yml` (need Developer ID cert + notary secrets); `build-app.sh --install` (replaces `/Applications/waked.app`).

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
