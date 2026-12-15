#!/bin/zsh
set -euo pipefail

# Serve a local GGUF model directory over LAN so the iPhone can download at
# Wi-Fi speed instead of going through the public CDN.
ROOT="${MODELS_DIR:-$PWD/models}"
PORT="${1:-8000}"
IP=$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || echo "127.0.0.1")

echo "Serving $ROOT"
echo "URL: http://$IP:$PORT/"
echo
echo "Example:"
echo "  xcrun devicectl device process launch --device <your-device-udid> \\"
echo "    --terminate-existing <your-bundle-id> \\"
echo "    --download qwen35-9b-iq4xs \\"
echo "    --download-url 'http://$IP:$PORT/Qwen3.5-9B-IQ4_XS.gguf'"
echo
cd "$ROOT"
exec python3 -m http.server "$PORT" --bind 0.0.0.0
