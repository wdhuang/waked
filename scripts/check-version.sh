#!/usr/bin/env bash
# Version rules for Resources/Info.plist, run by scripts/ci.sh and release.yml:
#   - the release tag (default v<CFBundleShortVersionString>) must be v<CFBundleShortVersionString>;
#   - CFBundleVersion must be an integer greater than CFBundleVersion at every other v<digit>* tag
#     reachable from HEAD, i.e. bump it whenever CFBundleShortVersionString changes.
# Usage: scripts/check-version.sh [tag]
set -euo pipefail
cd "$(dirname "$0")/.."

fail() {
    if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then echo "::error::$*"; else echo "error: $*" >&2; fi
    exit 1
}

PLIST="Resources/Info.plist"
SHORT="$(plutil -extract CFBundleShortVersionString raw -o - "$PLIST")"
BUILD="$(plutil -extract CFBundleVersion raw -o - "$PLIST")"
TAG="${1:-v$SHORT}"

[[ "$TAG" == "v$SHORT" ]] || fail "tag $TAG does not match CFBundleShortVersionString ($SHORT) in $PLIST"
[[ "$BUILD" =~ ^[0-9]+$ ]] || fail "CFBundleVersion in $PLIST must be an integer, got '$BUILD'"

TAGS="$(git tag -l 'v[0-9]*' --merged HEAD)"
if [[ -z "$TAGS" ]]; then
    msg="no v* tags reachable from HEAD (shallow checkout? needs fetch-depth: 0); skipped the CFBundleVersion check"
    if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then echo "::warning::$msg"; else echo "warning: $msg" >&2; fi
fi
for other in $TAGS; do
    [[ "$other" == "$TAG" ]] && continue
    other_build="$(git show "$other:$PLIST" | plutil -extract CFBundleVersion raw -o - -)" \
        || fail "cannot read CFBundleVersion from $PLIST at tag $other"
    [[ "$other_build" =~ ^[0-9]+$ ]] || fail "CFBundleVersion at tag $other is not an integer: '$other_build'"
    if (( 10#$BUILD <= 10#$other_build )); then
        fail "CFBundleVersion $BUILD must be greater than $other_build (from $other); bump it in $PLIST together with CFBundleShortVersionString"
    fi
done
echo "==> Version OK: $TAG (CFBundleVersion $BUILD)"
