# waked

macOS menu bar app that keeps a closed-lid MacBook awake on AC power and releases its sleep assertions on battery. User docs: [README.md](README.md).

## Verify

Pick the check that would catch your change breaking; a docs-only change needs only a re-read of the diff.

- `swift test`: unit and repo-rule tests, plus a compile of the AppKit target, which has no tests of its own.
- `./scripts/ci.sh`: exactly what CI runs; adds the universal build, signing, bundle and version checks.
- Not verification: `./scripts/build-app.sh --install` replaces `/Applications/waked.app`; `scripts/notarize.sh` and `release.yml` need Developer ID and notary secrets.
