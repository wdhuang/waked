#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="waked"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

UNIVERSAL=0
INSTALL=0

for arg in "$@"; do
    case "$arg" in
        --universal) UNIVERSAL=1 ;;
        --install) INSTALL=1 ;;
        -h|--help)
            echo "Usage: $0 [--universal] [--install]"
            echo "  --universal  Build a universal binary (arm64 + x86_64)"
            echo "  --install    Copy the built app bundle to /Applications"
            echo
            echo "Environment:"
            echo "  SIGN_IDENTITY  Codesigning identity (name or SHA-1), e.g. \"Developer ID Application: …\"."
            echo "                 Unset: ad-hoc signature (local use only)."
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

cd "$ROOT_DIR"

ARCH_FLAGS=""
if [[ "$UNIVERSAL" -eq 1 ]]; then
    ARCH_FLAGS="--arch arm64 --arch x86_64"
    echo "==> Building $APP_NAME (release, universal: arm64 + x86_64)..."
else
    echo "==> Building $APP_NAME (release)..."
fi

# shellcheck disable=SC2086
swift build -c release ${ARCH_FLAGS} ${SWIFT_BUILD_FLAGS:-}

# shellcheck disable=SC2086
BIN_DIR="$(swift build -c release ${ARCH_FLAGS} ${SWIFT_BUILD_FLAGS:-} --show-bin-path)"
BIN_PATH="$BIN_DIR/$APP_NAME"

if [[ ! -f "$BIN_PATH" ]]; then
    echo "Error: compiled binary not found at $BIN_PATH" >&2
    exit 1
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi
chmod +x "$MACOS_DIR/$APP_NAME"

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    # Distribution signing: Developer ID + hardened runtime + secure timestamp (required for notarization).
    echo "==> Signing with $SIGN_IDENTITY (hardened runtime)..."
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
else
    echo "==> Ad-hoc code signing (set SIGN_IDENTITY for a distributable build)..."
    codesign --force --sign - "$APP_BUNDLE"
fi
codesign --verify --strict "$APP_BUNDLE"

echo "==> Built: $APP_BUNDLE"

if [[ "$INSTALL" -eq 1 ]]; then
    TARGET="/Applications/${APP_NAME}.app"
    echo "==> Installing to $TARGET..."
    rm -rf "$TARGET"
    cp -R "$APP_BUNDLE" "$TARGET"
    echo "==> Installed: $TARGET"
fi
