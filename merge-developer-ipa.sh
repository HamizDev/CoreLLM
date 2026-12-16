#!/bin/sh
# Merge the two CoreLLM Developer IPA release parts on macOS / Linux.
# Usage:
#   ./merge-developer-ipa.sh [directory-containing-parts] [output.ipa]
# If no directory is given, looks in the current directory, then beside this script.

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

if [ "${1:-}" != "" ]; then
  DIR=$1
elif [ -f "CoreLLM-developer.ipa.part1" ] && [ -f "CoreLLM-developer.ipa.part2" ]; then
  DIR=$PWD
else
  DIR=$SCRIPT_DIR
fi

PART1="CoreLLM-developer.ipa.part1"
PART2="CoreLLM-developer.ipa.part2"
OUT=${2:-CoreLLM-developer.ipa}

EXPECT1="c0153b1b105bdd307a06d28bba79e24816a97d7cdc81262513cf5246d8245f68"
EXPECT2="5f0037ee43623a5e459ebb7153824d115f15a54b3c9c4aad2c907d1f7db7f98b"

cd -- "$DIR"

if [ ! -f "$PART1" ] || [ ! -f "$PART2" ]; then
  echo "Error: prerequisite parts not found in: $DIR" >&2
  echo "  Expected: $PART1 and $PART2" >&2
  exit 1
fi

sha256_file() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  elif command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v openssl >/dev/null 2>&1; then
    openssl dgst -sha256 "$1" | awk '{print $NF}'
  else
    return 1
  fi
}

have_hash=1
HASH1=$(sha256_file "$PART1" || true)
HASH2=$(sha256_file "$PART2" || true)
if [ -n "$HASH1" ] && [ -n "$HASH2" ]; then
  if [ "$HASH1" != "$EXPECT1" ]; then
    echo "Error: SHA-256 mismatch for $PART1" >&2
    echo "  expected: $EXPECT1" >&2
    echo "  actual:   $HASH1" >&2
    echo "The file may be incomplete or corrupted; re-download it from the v1.0.1 Release." >&2
    exit 1
  fi
  if [ "$HASH2" != "$EXPECT2" ]; then
    echo "Error: SHA-256 mismatch for $PART2" >&2
    echo "  expected: $EXPECT2" >&2
    echo "  actual:   $HASH2" >&2
    echo "The file may be incomplete or corrupted; re-download it from the v1.0.1 Release." >&2
    exit 1
  fi
  echo "SHA-256 verification passed for part1 and part2."
  have_hash=0
else
  echo "Warning: no SHA-256 tool found (shasum/sha256sum/openssl); skipping verification." >&2
fi

echo "Merging $PART1 + $PART2 -> $OUT ..."
cat -- "$PART1" "$PART2" > "$OUT"

if [ "$have_hash" -eq 0 ]; then
  OUT_HASH=$(sha256_file "$OUT" || true)
  if [ -n "$OUT_HASH" ]; then
    echo "SHA-256 $OUT: $OUT_HASH"
  fi
fi
echo "Done: $DIR/$OUT"
