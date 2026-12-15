#!/bin/zsh
set -euo pipefail

# 从 Terminal.ipa（a-Shell 2.3.2 完整版）准备嵌入 PeakLLM Developer 的运行时。
# 用法：scripts/prepare_ashell_runtime.sh /path/to/Terminal.ipa
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IPA="${1:-$ROOT/../a-Shell_2.4.0.ipa}"
ASHELL_RUNTIME="${ASHELL_RUNTIME:-$ROOT/../AShellRuntime}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ashell.XXXXXX")"

if [[ ! -f "$IPA" ]]; then
  echo "Terminal.ipa not found: $IPA" >&2
  exit 1
fi

echo "==> extracting $IPA"
unzip -q "$IPA" -d "$TMP"
APP="$(find "$TMP/Payload" -maxdepth 1 -type d -name '*.app' | head -1)"
if [[ -z "$APP" || ! -d "$APP/Frameworks" ]]; then
  echo "invalid Terminal.ipa: app bundle/Frameworks missing" >&2
  exit 1
fi

rm -rf "$ASHELL_RUNTIME/Frameworks" "$ASHELL_RUNTIME/root"
mkdir -p "$ASHELL_RUNTIME/Frameworks" "$ASHELL_RUNTIME/root"

echo "==> copying frameworks"
rsync -a "$APP/Frameworks/" "$ASHELL_RUNTIME/Frameworks/"

echo "==> copying resources"
for item in "$APP"/*; do
  base="$(basename "$item")"
  case "$base" in
    Frameworks|PlugIns|_CodeSignature|Info.plist|PkgInfo|Assets.car|embedded.mobileprovision)
      continue ;;
    *.lproj|Settings.bundle|AppIcon*|DisplayIcon*|Terminal|a-Shell|a-Shell-mini)
      continue ;;
  esac
  rsync -a "$item" "$ASHELL_RUNTIME/root/"
done

# 追加 terminal_worse 的 termenv/apt/dpkg 脚本（a-Shell 的 sh 可执行它们）
if [[ -d "$ASHELL_RUNTIME/extra-bin" ]]; then
  mkdir -p "$ASHELL_RUNTIME/root/bin"
  cp -R "$ROOT/extra-bin/"* "$ROOT/root/bin/" 2>/dev/null || true
  chmod +x "$ROOT/root/bin/"* 2>/dev/null || true
fi

# 记录来源
cat > "$ASHELL_RUNTIME/SOURCE.txt" <<EOF
Prepared from: $IPA
Source app: $APP
Frameworks: $(find "$ASHELL_RUNTIME/Frameworks" -maxdepth 1 -name '*.framework' | wc -l | tr -d ' ')
Root resources: $(du -sh "$ASHELL_RUNTIME/root" | cut -f1)
EOF
du -sh "$ASHELL_RUNTIME/Frameworks" "$ASHELL_RUNTIME/root"
echo "AShellRuntime ready at $ASHELL_RUNTIME"
