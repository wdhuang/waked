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
SIGN_IDENTITY="Developer ID Application: …" ./scripts/build-app.sh --universal   # hardened-runtime distribution signing
NOTARY_PROFILE=<profile> ./scripts/notarize.sh dist/waked.app dist/waked.zip     # notarize + staple + zip
```

## Releasing

`.github/workflows/release.yml` runs on `v*` tag push: tests → import Developer ID cert into a temp keychain → build universal + sign (hardened runtime) → notarize + staple → verify the zip with `spctl` → `gh release create` (asset `waked-<tag>-universal.zip`, SHA-256 in notes).

1. Bump `CFBundleShortVersionString` (and `CFBundleVersion`) in `Resources/Info.plist` — the workflow fails if the tag ≠ `v<CFBundleShortVersionString>` or the release already exists.
2. Commit, then `git tag vX.Y.Z && git push origin vX.Y.Z`.
3. `workflow_dispatch` (manual run) = dry run: same pipeline, zip uploaded as a workflow artifact, no release.

Required repo secrets: `DEVELOPER_ID_P12_BASE64`, `DEVELOPER_ID_P12_PASSWORD` (exported "Developer ID Application" cert + private key), `NOTARY_KEY_P8` (App Store Connect API key file contents), `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID`.

## Key Design Constraints

- No root / `sudo` / `pmset disablesleep`: relies strictly on `kIOPMAssertionTypePreventSystemSleep` (`PreventSystemSleep`) and optional `kIOPMAssertionTypePreventUserIdleDisplaySleep`.
- Battery mode is intentionally out of scope for v1: switching to battery always releases assertions and enters `.standbyOnBattery` for thermal/battery safety.
- Event-driven monitoring (`IOPSNotificationCreateRunLoopSource`, `IOServiceAddInterestNotification` on `IOPMrootDomain`, `CGDisplayRegisterReconfigurationCallback`) — avoid polling timers.
