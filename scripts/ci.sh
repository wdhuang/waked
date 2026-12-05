#!/usr/bin/env bash
# The CI gate: .github/workflows/ci.yml runs exactly this script. It replaces
# dist/waked.app (ad-hoc signed unless SIGN_IDENTITY is set) and installs nothing.
set -euo pipefail
cd "$(dirname "$0")/.."

swift test
./scripts/check-version.sh
./scripts/build-app.sh --universal
codesign --verify --deep --strict dist/waked.app
plutil -lint dist/waked.app/Contents/Info.plist
if [[ ! -f dist/waked.app/Contents/Resources/AppIcon.icns ]]; then
    echo "error: dist/waked.app is missing Contents/Resources/AppIcon.icns" >&2
    exit 1
fi
echo "==> CI gate passed"
