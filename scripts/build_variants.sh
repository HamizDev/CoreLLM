#!/bin/zsh
# Build CoreLLM Public (Release) and Developer (ReleaseDev) variants and package
# unsigned IPAs under dist/. Optionally sign + install when signing environment
# variables are provided.
#
# Optional signing environment variables:
#   SIGN_IDENTITY        e.g. "Apple Development: Your Name (XXXXXXXXXX)"
#   SIGN_KEYCHAIN        path to a keychain-db containing SIGN_IDENTITY
#   PROVISIONING_PROFILE path to an embedded.mobileprovision
#   SIGN_ENTITLEMENTS    path to an entitlements plist (default: scripts/entitlements.plist)
#   DEVICE               device UDID for optional devicectl install
#   BUNDLE_ID            bundle identifier used for optional devicectl launch
#   ASHELL_RUNTIME       prepared a-Shell runtime directory (default: $ROOT/AShellRuntime)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ASHELL_RUNTIME="${ASHELL_RUNTIME:-$ROOT/AShellRuntime}"
DIST="${DIST:-$ROOT/dist}"
mkdir -p "$DIST"

cd "$ROOT"
if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate >/dev/null
fi

strip_signature_and_profile() {
  local app="$1"
  rm -rf "$app"/*.mobileprovision "$app/embedded.mobileprovision" "$app/_CodeSignature"
  find "$app" -name ".DS_Store" -delete 2>/dev/null || true
  find "$app" -type f \( -name '*.dylib' -o -name '*.so' -o -perm -111 \) -print0 2>/dev/null |
    while IFS= read -r -d '' f; do
      file -b "$f" | grep -q 'Mach-O' || continue
      codesign --remove-signature "$f" >/dev/null 2>&1 || true
    done
}

package_unsigned_ipa() {
  local app="$1" out="$2"
  local stage
  stage="$(mktemp -d "${TMPDIR:-/tmp}/corellm-ipa.XXXXXX")"
  mkdir -p "$stage/Payload"
  cp -R "$app" "$stage/Payload/"
  rm -f "$out"
  (cd "$stage" && zip -qry -1 "$out" Payload)
  rm -rf "$stage"
}

build_variant() {
  local variant="$1" config="$2" name="$3"
  local app="$ROOT/build/Build/Products/$config-iphoneos/$name.app"
  echo "==> $variant ($config / $name.app)"
  xcodebuild -project CoreLLM.xcodeproj -scheme CoreLLM -configuration "$config" \
    -sdk iphoneos -destination 'generic/platform=iOS' \
    -derivedDataPath build CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build -quiet

  if [[ "$variant" == "developer" ]]; then
    local vendor="$ROOT/vendor"
    mkdir -p "$app/Frameworks"
    if [[ -f "$vendor/libssh/libssh.4.dylib" ]]; then
      cp "$vendor/libssh/libssh.4.dylib" "$app/Frameworks/libssh.4.dylib"
    fi
    if [[ -d "$vendor/openssl.framework" ]]; then
      rm -rf "$app/Frameworks/openssl.framework"
      rsync -a --exclude '_CodeSignature' "$vendor/openssl.framework" "$app/Frameworks/"
      chmod +x "$app/Frameworks/openssl.framework/openssl"
    fi
    if [[ -d "$ASHELL_RUNTIME/Frameworks" ]]; then
      echo "    embedding a-Shell runtime (Frameworks + resources)"
      rsync -a "$ASHELL_RUNTIME/Frameworks/" "$app/Frameworks/"
      if [[ -d "$ASHELL_RUNTIME/root" ]]; then
        rsync -a --exclude 'PrivacyInfo.xcprivacy' --exclude 'Info.plist' \
          --exclude 'CoreLLM*' --exclude 'CoreLLM*' --exclude '_CodeSignature' --exclude 'localCertificate*' \
          "$ASHELL_RUNTIME/root/" "$app/"
      fi
    fi
  fi

  if [[ -n "${SIGN_IDENTITY:-}" && -n "${SIGN_KEYCHAIN:-}" && -n "${PROVISIONING_PROFILE:-}" ]]; then
    local entitlements="${SIGN_ENTITLEMENTS:-$ROOT/scripts/entitlements.plist}"
    cp "$PROVISIONING_PROFILE" "$app/embedded.mobileprovision"
    if [[ "$variant" == "developer" && -d "$ASHELL_RUNTIME/Frameworks" ]]; then
      local sign_dirs=() d
      for d in "$app/Frameworks" "$app/usr" "$app/Library" "$app/bin" "$app/sbin"; do
        [[ -d "$d" ]] && sign_dirs+=("$d")
      done
      find "${sign_dirs[@]}" -type f \( -name '*.dylib' -o -name '*.so' -o -perm -111 \) -print0 |
        while IFS= read -r -d '' f; do
          file -b "$f" | grep -q 'Mach-O' || continue
          codesign -f --keychain "$SIGN_KEYCHAIN" -s "$SIGN_IDENTITY" --timestamp=none "$f" >/dev/null
        done
      find "$app/Frameworks" -type d -name '*.framework' -print |
        awk '{ print length($0) "\t" $0 }' | sort -rn | cut -f2- |
        while IFS= read -r fw; do
          codesign -f --keychain "$SIGN_KEYCHAIN" -s "$SIGN_IDENTITY" --timestamp=none "$fw" >/dev/null
        done
    else
      local fw
      for fw in "$app"/Frameworks/*.framework; do
        [[ -d "$fw" ]] || continue
        codesign -f --keychain "$SIGN_KEYCHAIN" -s "$SIGN_IDENTITY" --timestamp=none "$fw" >/dev/null
      done
    fi
    codesign -f --keychain "$SIGN_KEYCHAIN" -s "$SIGN_IDENTITY" \
      --entitlements "$entitlements" --timestamp=none "$app" >/dev/null
  else
    strip_signature_and_profile "$app"
  fi

  local out="$DIST/CoreLLM-$variant.ipa"
  package_unsigned_ipa "$app" "$out"
  echo "    IPA: $out"
  echo "    APP: $app"

  if [[ -n "${DEVICE:-}" ]]; then
    echo "==> installing $variant build on device $DEVICE"
    xcrun devicectl device install app --device "$DEVICE" "$app" 2>&1 | tail -4
    if [[ "$variant" == "developer" && -n "${BUNDLE_ID:-}" ]]; then
      xcrun devicectl device process launch --device "$DEVICE" --terminate-existing "$BUNDLE_ID" 2>&1 | tail -3 || true
    fi
  fi
}

TARGET_VARIANT="${1:-all}"
case "$TARGET_VARIANT" in
  public)
    build_variant public Release CoreLLM
    ls -lh "$DIST/CoreLLM-public.ipa"
    ;;
  developer)
    build_variant developer ReleaseDev CoreLLMDev
    ls -lh "$DIST/CoreLLM-developer.ipa"
    ;;
  all|*)
    build_variant public Release CoreLLM
    build_variant developer ReleaseDev CoreLLMDev
    ls -lh "$DIST/CoreLLM-public.ipa" "$DIST/CoreLLM-developer.ipa"
    ;;
esac
