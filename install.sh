#!/usr/bin/env bash
# Build MarkItDown GUI from source and install it to ~/Applications.
#
#   git clone https://github.com/Xelaflash/markitdown-gui.git
#   cd markitdown-gui
#   ./install.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="MarkItDown GUI"
DEST_DIR="$HOME/Applications"

fail() { echo "error: $*" >&2; exit 1; }

# --- Requirements ----------------------------------------------------------
[[ "$(uname -s)" == "Darwin" ]] || fail "MarkItDown GUI only runs on macOS."

MACOS_MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
(( MACOS_MAJOR >= 14 )) || fail "macOS 14 (Sonoma) or later is required. You have $(sw_vers -productVersion)."

if ! xcode-select -p >/dev/null 2>&1; then
  echo "error: the Xcode Command Line Tools are not installed." >&2
  echo "Install them with:" >&2
  echo "    xcode-select --install" >&2
  echo "then run ./install.sh again." >&2
  exit 1
fi
command -v swift >/dev/null 2>&1 || fail "swift not found. Run: xcode-select --install"

# --- Build -----------------------------------------------------------------
"$ROOT/scripts/fetch-uv.sh"
"$ROOT/scripts/build-app.sh"

# --- Install ---------------------------------------------------------------
if pgrep -xq "MarkItDownGUI"; then
  echo "Quitting the running copy of $APP_NAME…"
  osascript -e "quit app \"$APP_NAME\"" >/dev/null 2>&1 || true
  sleep 1
fi

mkdir -p "$DEST_DIR"
rm -rf "$DEST_DIR/$APP_NAME.app"
ditto "$ROOT/build/$APP_NAME.app" "$DEST_DIR/$APP_NAME.app"

# Register with Launch Services so the Dock and "Open With" know about it.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
  -f "$DEST_DIR/$APP_NAME.app" >/dev/null 2>&1 || true

echo
echo "Installed: $DEST_DIR/$APP_NAME.app"
echo "Next step: open $APP_NAME from ~/Applications."
echo "  (or run: open \"$DEST_DIR/$APP_NAME.app\")"
