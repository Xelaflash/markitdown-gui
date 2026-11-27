#!/usr/bin/env bash
# Build "build/MarkItDown GUI.app": compile the Swift package, assemble the
# bundle, copy in uv and the license files, then ad-hoc sign it.
#
# Requires build/uv (run scripts/fetch-uv.sh first).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../versions.env
source "$ROOT/versions.env"

APP_NAME="MarkItDown GUI"
EXECUTABLE="MarkItDownGUI"
BUILD_DIR="$ROOT/build"
APP="$BUILD_DIR/$APP_NAME.app"
UV_BIN="$BUILD_DIR/uv"

if [[ ! -x "$UV_BIN" ]]; then
  echo "error: $UV_BIN not found. Run scripts/fetch-uv.sh first." >&2
  exit 1
fi

echo "Compiling (release)…"
swift build -c release --package-path "$ROOT" --product "$EXECUTABLE"
BIN_DIR="$(swift build -c release --package-path "$ROOT" --show-bin-path)"

echo "Assembling $APP_NAME.app…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/licenses"

install -m 0755 "$BIN_DIR/$EXECUTABLE" "$APP/Contents/MacOS/$EXECUTABLE"

sed -e "s/__APP_VERSION__/${APP_VERSION}/g" \
    -e "s/__MARKITDOWN_VERSION__/${MARKITDOWN_VERSION}/g" \
    -e "s/__PYTHON_VERSION__/${PYTHON_VERSION}/g" \
    -e "s/__UV_VERSION__/${UV_VERSION}/g" \
    "$ROOT/Resources/Info.plist" > "$APP/Contents/Info.plist"
plutil -lint -s "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
install -m 0755 "$UV_BIN" "$APP/Contents/Resources/uv"

# The engine lock must match the pinned MarkItDown version.
LOCK="$ROOT/engine/requirements.lock"
if ! grep -q "^markitdown==${MARKITDOWN_VERSION}\b" "$LOCK"; then
  echo "error: engine/requirements.lock does not pin markitdown==${MARKITDOWN_VERSION}." >&2
  echo "Run scripts/lock-engine.sh and commit the result." >&2
  exit 1
fi
if ! grep -q -- '--hash=sha256:' "$LOCK"; then
  echo "error: engine/requirements.lock has no hashes. Run scripts/lock-engine.sh." >&2
  exit 1
fi
cp "$LOCK" "$APP/Contents/Resources/requirements.lock"

cp "$ROOT/LICENSE" "$APP/Contents/Resources/licenses/LICENSE"
cp "$ROOT/THIRD_PARTY_NOTICES.md" "$APP/Contents/Resources/licenses/THIRD_PARTY_NOTICES.md"
cp "$ROOT"/licenses/* "$APP/Contents/Resources/licenses/"

echo "Signing (ad-hoc)…"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

echo "Built: $APP"
