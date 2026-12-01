#!/usr/bin/env bash
# Notarize and staple a signed app bundle, then package it as a distributable zip.
#
# Usage: scripts/notarize.sh <path/to/waked.app> <path/to/output.zip>
#
# Credentials (one of):
#   NOTARY_PROFILE                                  keychain profile from `xcrun notarytool store-credentials`
#   NOTARY_KEY_PATH + NOTARY_KEY_ID + NOTARY_ISSUER_ID   App Store Connect API key (.p8)
set -euo pipefail

if [[ $# -ne 2 ]]; then
    echo "Usage: $0 <app-bundle> <output-zip>" >&2
    exit 1
fi

APP_BUNDLE="$1"
OUTPUT_ZIP="$2"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    AUTH=(--keychain-profile "$NOTARY_PROFILE")
elif [[ -n "${NOTARY_KEY_PATH:-}" && -n "${NOTARY_KEY_ID:-}" && -n "${NOTARY_ISSUER_ID:-}" ]]; then
    AUTH=(--key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")
else
    echo "Error: set NOTARY_PROFILE, or NOTARY_KEY_PATH + NOTARY_KEY_ID + NOTARY_ISSUER_ID" >&2
    exit 1
fi

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

SUBMIT_ZIP="$WORK_DIR/submit.zip"
RESULT_JSON="$WORK_DIR/result.json"

echo "==> Zipping $APP_BUNDLE for submission..."
ditto -c -k --keepParent "$APP_BUNDLE" "$SUBMIT_ZIP"

echo "==> Submitting to Apple notary service (this can take a few minutes)..."
# Don't trust the exit code alone: check the reported status explicitly.
xcrun notarytool submit "$SUBMIT_ZIP" "${AUTH[@]}" --wait --timeout 30m --output-format json \
    > "$RESULT_JSON" || true
cat "$RESULT_JSON"; echo

# plutil may print its errors to stdout, so discard its output entirely on failure.
STATUS="$(plutil -extract status raw -o - "$RESULT_JSON" 2>/dev/null)" || STATUS="unknown"
SUBMISSION_ID="$(plutil -extract id raw -o - "$RESULT_JSON" 2>/dev/null)" || SUBMISSION_ID=""

if [[ "$STATUS" != "Accepted" ]]; then
    echo "Error: notarization status is '$STATUS'" >&2
    if [[ -n "$SUBMISSION_ID" ]]; then
        echo "==> Notary log for $SUBMISSION_ID:" >&2
        xcrun notarytool log "$SUBMISSION_ID" "${AUTH[@]}" >&2 || true
    fi
    exit 1
fi

echo "==> Stapling notarization ticket..."
xcrun stapler staple "$APP_BUNDLE"
xcrun stapler validate "$APP_BUNDLE"

echo "==> Packaging $OUTPUT_ZIP..."
mkdir -p "$(dirname "$OUTPUT_ZIP")"
rm -f "$OUTPUT_ZIP"
ditto -c -k --keepParent "$APP_BUNDLE" "$OUTPUT_ZIP"

echo "==> Notarized: $OUTPUT_ZIP"
