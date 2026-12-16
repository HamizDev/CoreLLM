#!/bin/zsh
# Build and sign CoreLLM Public, then optionally install and launch it on a device.
# All signing values come from environment variables so no credentials live in source.
#
# Required:
#   SIGN_IDENTITY, SIGN_KEYCHAIN, PROVISIONING_PROFILE
# Optional:
#   DEVICE (UDID), BUNDLE_ID
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
: "${SIGN_IDENTITY:?Set SIGN_IDENTITY to a codesigning identity}"
: "${SIGN_KEYCHAIN:?Set SIGN_KEYCHAIN to a keychain-db path}"
: "${PROVISIONING_PROFILE:?Set PROVISIONING_PROFILE to a .mobileprovision path}"
ENTITLEMENTS="${SIGN_ENTITLEMENTS:-$ROOT/scripts/entitlements.plist}"
APP="$ROOT/build/Build/Products/Release-iphoneos/CoreLLM.app"

cd "$ROOT"
if command -v xcodegen >/dev/null 2>&1; then xcodegen generate >/dev/null; fi
xcodebuild -project CoreLLM.xcodeproj -scheme CoreLLM -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build -quiet

cp "$PROVISIONING_PROFILE" "$APP/embedded.mobileprovision"
if [[ -d "$APP/Frameworks/llama.framework" ]]; then
  codesign -f --keychain "$SIGN_KEYCHAIN" -s "$SIGN_IDENTITY" --timestamp=none "$APP/Frameworks/llama.framework" >/dev/null
fi
codesign -f --keychain "$SIGN_KEYCHAIN" -s "$SIGN_IDENTITY" \
  --entitlements "$ENTITLEMENTS" --timestamp=none "$APP" >/dev/null

if [[ -n "${DEVICE:-}" ]]; then
  xcrun devicectl device install app --device "$DEVICE" "$APP" 2>&1 | tail -6
  if [[ -n "${BUNDLE_ID:-}" ]]; then
    xcrun devicectl device process launch --device "$DEVICE" --terminate-existing "$BUNDLE_ID" 2>&1 | tail -3 || true
  fi
fi
