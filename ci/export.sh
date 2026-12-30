#!/bin/bash
# Validates required iOS settings and exports the Xcode project headless with Godot.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

if [ ! -x "$GODOT_BIN" ]; then
  stop "Godot executable not found" "Run ci/godot.sh before ci/export.sh."
fi

etc2="$(godot_meta import_etc2_astc || true)"
icon="$(godot_meta config_icon || true)"
short_ver="$(godot_meta short_version || true)"
ver="$(godot_meta version || true)"
bundle_id="$(godot_meta bundle_id || true)"
team_id="$(godot_meta team_id || true)"
export_project_only="$(godot_meta export_project_only || true)"
preset_name="$(godot_meta preset_name || true)"
export_dir="$(godot_meta export_dir)"
export_name="$(godot_meta export_name)"
xcodeproj="$(godot_meta xcodeproj)"
pbxproj="$(godot_meta pbxproj)"
pck="$(godot_meta pck)"

if [ "$etc2" != "true" ]; then
  stop "ETC2/ASTC texture compression is disabled" "Set textures/vram_compression/import_etc2_astc=true in project.godot or headless iOS export fails."
fi
if [ -z "$icon" ]; then
  stop "Project icon is missing" "Set application/config/icon in project.godot (and icons/icon_1024x1024 in export_presets.cfg) so Godot generates every required iOS AppIcon size."
fi
if [ -z "$short_ver" ] || [ -z "$ver" ]; then
  stop "iOS version fields are missing" "Set application/short_version and application/version in export_presets.cfg. Empty versions leave broken MARKETING_VERSION/CURRENT_PROJECT_VERSION entries in project.pbxproj."
fi
if [ -z "$bundle_id" ] || [ -z "$team_id" ]; then
  stop "Bundle ID or App Store Team ID is missing" "Set application/bundle_identifier and a 10-character application/app_store_team_id in export_presets.cfg."
fi
if [ "$export_project_only" != "true" ]; then
  stop "Export Project Only is disabled" "Set application/export_project_only=true in export_presets.cfg so Godot exports the Xcode project without invoking codesign."
fi

make_out
if [ ! -d ".godot/imported" ]; then
  echo "=== Importing Godot resources ==="
  "$GODOT_BIN" --headless --path . --import || true
fi

rm -rf "${export_dir:?}"
mkdir -p "$export_dir"
export_dir_abs="$(cd "$export_dir" && pwd)"
ipa_export_abs="$export_dir_abs/${export_name}.ipa"

echo "=== Exporting iOS Xcode project headless ($preset_name -> $ipa_export_abs) ==="
"$GODOT_BIN" --headless --path . --export-release "$preset_name" "$ipa_export_abs"

if [ ! -f "$pbxproj" ]; then
  stop "Xcode project was not exported" "Expected $pbxproj after Godot headless export."
fi
if ! plutil -lint "$pbxproj" >/dev/null; then
  stop "Exported project.pbxproj is malformed" "plutil -lint failed on $pbxproj. Check that icon, short_version, version, bundle_identifier, and app_store_team_id are all non-empty."
fi
if [ ! -s "$pck" ]; then
  stop "Game .pck file was not exported" "Expected non-empty $pck beside $xcodeproj."
fi
if grep -aqE 'ci-out/|docs/game\.png' "$pck"; then
  stop "Build files ended up in the game" "Godot packed files from ci-out/ or docs/ into $pck. Keep an empty .gdignore in both folders."
fi

iconset="$export_dir/$export_name/Images.xcassets/AppIcon.appiconset"
icon_count=0
if [ -d "$iconset" ]; then
  icon_count="$(find "$iconset" -maxdepth 1 -name '*.png' | wc -l | tr -d '[:space:]')"
fi
if [ "$icon_count" -lt 16 ]; then
  stop "Missing exported iOS app icons" "Expected at least 16 PNG icons under $iconset, found $icon_count."
fi

info_plist="$export_dir/$export_name/${export_name}-Info.plist"
if [ ! -f "$info_plist" ]; then
  stop "Exported Info.plist is missing" "Expected $info_plist after Godot headless export."
fi
if ! grep -q "UIApplicationSceneManifest" "$info_plist"; then
  stop "UIApplicationSceneManifest missing from Info.plist" "Xcode 27 / iOS 27 requires UIKit scene support (added in Godot 4.6.2, PR #116395)."
fi

echo "Exported $xcodeproj ($icon_count iOS AppIcon PNGs, $(du -h "$pck" | awk '{print $1}') .pck)."
