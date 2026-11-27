#!/usr/bin/env bash
# Download the pinned uv release for this Mac's architecture, verify its
# SHA-256 checksum against versions.env, and extract the binary to build/uv.
#
# Usage: scripts/fetch-uv.sh            (auto-detects the architecture)
#        ARCH=x86_64 scripts/fetch-uv.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../versions.env
source "$ROOT/versions.env"

BUILD_DIR="$ROOT/build"
OUT="$BUILD_DIR/uv"
STAMP="$BUILD_DIR/uv.version"

ARCH="${ARCH:-$(uname -m)}"
case "$ARCH" in
  arm64|aarch64) TRIPLE_ARCH="aarch64"; EXPECTED_SHA="$UV_SHA256_AARCH64" ;;
  x86_64)        TRIPLE_ARCH="x86_64";  EXPECTED_SHA="$UV_SHA256_X86_64" ;;
  *) echo "error: unsupported architecture: $ARCH" >&2; exit 1 ;;
esac

ASSET="uv-${TRIPLE_ARCH}-apple-darwin"
STAMP_VALUE="${UV_VERSION} ${ASSET} ${EXPECTED_SHA}"

if [[ -x "$OUT" && -f "$STAMP" && "$(cat "$STAMP")" == "$STAMP_VALUE" ]]; then
  echo "uv $UV_VERSION ($TRIPLE_ARCH) already present at build/uv"
  exit 0
fi

URL="https://github.com/astral-sh/uv/releases/download/${UV_VERSION}/${ASSET}.tar.gz"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Downloading uv $UV_VERSION ($TRIPLE_ARCH)…"
if ! curl --fail --location --silent --show-error --retry 3 -o "$TMP/uv.tar.gz" "$URL"; then
  echo "error: could not download $URL" >&2
  exit 1
fi

ACTUAL_SHA="$(shasum -a 256 "$TMP/uv.tar.gz" | awk '{print $1}')"
if [[ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]]; then
  echo "error: checksum mismatch for $ASSET.tar.gz" >&2
  echo "  expected: $EXPECTED_SHA" >&2
  echo "  actual:   $ACTUAL_SHA" >&2
  echo "The download may be corrupt or tampered with. Aborting." >&2
  exit 1
fi
echo "Checksum OK."

mkdir -p "$TMP/extract" "$BUILD_DIR"
tar -xzf "$TMP/uv.tar.gz" -C "$TMP/extract"
if [[ ! -f "$TMP/extract/$ASSET/uv" ]]; then
  echo "error: uv binary not found in archive" >&2
  exit 1
fi

install -m 0755 "$TMP/extract/$ASSET/uv" "$OUT"
echo "$STAMP_VALUE" > "$STAMP"
echo "uv $UV_VERSION installed to build/uv"
