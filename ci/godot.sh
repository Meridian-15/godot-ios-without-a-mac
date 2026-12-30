#!/bin/bash
# Downloads Godot for macOS (arm64) and its iOS export template without sudo,
# verifies both archives against pinned SHA-512 checksums, and unpacks only ios.zip
# plus version.txt into Godot's standard user export_templates directory.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

work="$(mktemp -d "$TEMP/godot-dl-$RUN.XXXXXX")"
trap 'rm -rf "${work:?}"' EXIT

if [ ! -x "$GODOT_BIN" ]; then
  echo "=== Downloading Godot $GODOT_RELEASE (macOS arm64) ==="
  curl -fSL --retry 3 --retry-delay 5 "$GODOT_MAC_URL" -o "$work/$GODOT_MAC_ASSET"
  echo "Verifying SHA-512 for $GODOT_MAC_ASSET..."
  verify_sha512 "$work/$GODOT_MAC_ASSET" "$GODOT_MAC_SHA512"
  mkdir -p "$GODOT_CACHE_DIR"
  rm -rf "$GODOT_CACHE_DIR/Godot.app"
  unzip -q -o "$work/$GODOT_MAC_ASSET" -d "$GODOT_CACHE_DIR"
  xattr -dr com.apple.quarantine "$GODOT_CACHE_DIR/Godot.app" 2>/dev/null || true
else
  echo "Using cached Godot binary: $GODOT_BIN"
fi

if [ ! -s "$GODOT_TPL_DIR/ios.zip" ] || [ ! -s "$GODOT_TPL_DIR/version.txt" ]; then
  echo "=== Downloading Godot $GODOT_RELEASE export templates ==="
  curl -fSL --retry 3 --retry-delay 5 "$GODOT_TPL_URL" -o "$work/$GODOT_TPL_ASSET"
  echo "Verifying SHA-512 for $GODOT_TPL_ASSET..."
  verify_sha512 "$work/$GODOT_TPL_ASSET" "$GODOT_TPL_SHA512"
  mkdir -p "$work/tpl"
  unzip -q -j -o "$work/$GODOT_TPL_ASSET" "templates/version.txt" "templates/ios.zip" -d "$work/tpl"
  ver_dir="$(tr -d '\r\n ' < "$work/tpl/version.txt")"
  if [ -z "$ver_dir" ]; then
    ver_dir="${GODOT_VERSION}.stable"
  fi
  target_dir="$GODOT_TPL_BASE/$ver_dir"
  mkdir -p "$target_dir"
  mv -f "$work/tpl/version.txt" "$work/tpl/ios.zip" "$target_dir/"
  ls -lh "$target_dir"
else
  echo "Using cached iOS export template: $GODOT_TPL_DIR/ios.zip"
fi

if [ ! -x "$GODOT_BIN" ]; then
  stop "Godot executable not found" "Expected executable at $GODOT_BIN after unpacking $GODOT_MAC_ASSET."
fi
if [ ! -s "$GODOT_TPL_DIR/ios.zip" ]; then
  stop "Godot iOS export template missing" "Expected non-empty $GODOT_TPL_DIR/ios.zip after unpacking $GODOT_TPL_ASSET."
fi

tell GODOT_BIN "$GODOT_BIN"
echo "Godot version: $("$GODOT_BIN" --version)"
