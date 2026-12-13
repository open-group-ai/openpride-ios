#!/bin/sh
# Signed App Store archive of run.openpride.app (local only; uploading is the release owner's step).
# Usage: ios/scripts/archive.sh <build-number> [output-dir]
# Needs an "Apple Distribution" identity for team 4W6N6K8TQ9 in SIGN_KEYCHAIN and the
# App Store provisioning profile "GrupoOpen AppStore openpride" for run.openpride.app
# (with the Associated Domains capability).
set -eu
BUILD=${1:?build number, e.g. 202612050001}
OUT=${2:-"$HOME/OpenPride-build"}
KC=${SIGN_KEYCHAIN:-}
cd "$(dirname "$0")/.."
mkdir -p "$OUT"
[ -n "$KC" ] && security unlock-keychain "$KC"
if command -v tuist >/dev/null 2>&1; then
  tuist generate --no-open
  PROJ="-workspace OpenPride.xcworkspace"
else
  xcodegen generate
  PROJ="-project OpenPride.xcodeproj"
fi
SIGN_FLAGS=""
[ -n "$KC" ] && SIGN_FLAGS="OTHER_CODE_SIGN_FLAGS=--keychain=$KC"
# shellcheck disable=SC2086
xcodebuild $PROJ -scheme OpenPride -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$OUT/OpenPride-$BUILD.xcarchive" archive \
  CURRENT_PROJECT_VERSION="$BUILD" $SIGN_FLAGS \
  2>&1 | tee "$OUT/archive-$BUILD.log" | grep -E 'error:|ARCHIVE (SUCCEEDED|FAILED)'
