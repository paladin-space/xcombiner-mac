#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${XCOMBINER_NODE_VERSION:-22.19.0}"
ARCH="${XCOMBINER_NODE_ARCH:-arm64}"
CACHE="$ROOT/build/node-cache"
DEST="$ROOT/Vendor/node"
TARBALL="node-v${VERSION}-darwin-${ARCH}.tar.gz"
BASE="https://nodejs.org/dist/v${VERSION}"

mkdir -p "$CACHE" "$ROOT/Vendor"

if [ -x "$DEST" ]; then
  if "$DEST" -v | grep -q "v${VERSION}"; then
    echo "Using cached Node $VERSION at $DEST"
    exit 0
  fi
fi

if [ ! -f "$CACHE/$TARBALL" ]; then
  curl -fsSL "$BASE/$TARBALL" -o "$CACHE/$TARBALL"
fi
curl -fsSL "$BASE/SHASUMS256.txt" -o "$CACHE/SHASUMS256.txt"
(
  cd "$CACHE"
  grep "  ${TARBALL}$" SHASUMS256.txt | shasum -a 256 -c -
)

rm -rf "$CACHE/extract"
mkdir -p "$CACHE/extract"
tar -xzf "$CACHE/$TARBALL" -C "$CACHE/extract"
cp "$CACHE/extract/node-v${VERSION}-darwin-${ARCH}/bin/node" "$DEST"
chmod +x "$DEST"
"$DEST" -v
echo "Wrote $DEST"
