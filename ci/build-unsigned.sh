#!/bin/bash
# Compiles an unsigned Release iphoneos (arm64) binary from the Godot-exported
# Xcode project and packs ci-out/<Name>-unsigned.ipa. Needs no Apple account.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

xcodeproj="$(godot_meta xcodeproj)"
export_name="$(godot_meta export_name)"

if [ ! -d "$xcodeproj" ]; then
  stop "Missing Xcode project" "Run ci/export.sh before ci/build-unsigned.sh."
fi

work="$(mktemp -d "$TEMP/godot-unsigned-$RUN.XXXXXX")"
trap 'rm -rf "${work:?}"' EXIT

mkdir -p "$OUT_DIR" "$work/ipa/Payload"
out_abs="$(cd "$OUT_DIR" && pwd)"

echo "=== Building unsigned Release iOS device app ($export_name) ==="
xcodebuild build \
  -project "$xcodeproj" \
  -scheme "$export_name" \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$work/derived" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM=""

app_path="$(find_app_bundle "$work/derived/Build/Products/Release-iphoneos" "$export_name" || true)"
if [ -z "$app_path" ] || [ ! -d "$app_path" ]; then
  stop "Unsigned Release .app bundle was not created" "Expected a .app bundle under $work/derived/Build/Products/Release-iphoneos."
fi

bin_path="$app_path/$export_name"
if [ ! -s "$bin_path" ] || [ ! -x "$bin_path" ]; then
  stop "Compiled iOS binary missing from .app bundle" "Expected executable binary at $bin_path."
fi
bin_info="$(file "$bin_path")"
echo "$bin_info"
case "$bin_info" in
  *arm64*) ;;
  *) stop "Compiled iOS binary is not arm64" "file reported: $bin_info" ;;
esac

if [ ! -s "$app_path/${export_name}.pck" ]; then
  stop "Game .pck missing from .app bundle" "Expected non-empty $app_path/${export_name}.pck inside $app_path."
fi
if [ ! -s "$app_path/Info.plist" ]; then
  stop "Info.plist missing from .app bundle" "Expected non-empty $app_path/Info.plist inside $app_path."
fi

cp -R "$app_path" "$work/ipa/Payload/"
out_ipa="$out_abs/${export_name}-unsigned.ipa"
rm -f "$out_ipa"
(cd "$work/ipa" && zip -qry "$out_ipa" Payload)

if [ ! -s "$out_ipa" ]; then
  stop "Failed to package unsigned .ipa" "$out_ipa was not created."
fi

entries_file="$work/ipa-entries.txt"
unzip -Z1 "$out_ipa" > "$entries_file"
app_dir_name="$(basename "$app_path")"
if ! grep -Fqx "Payload/${app_dir_name}/${export_name}" "$entries_file"; then
  stop "Unsigned .ipa is missing app binary" "Expected Payload/${app_dir_name}/${export_name} inside $out_ipa."
fi
if ! grep -Fqx "Payload/${app_dir_name}/${export_name}.pck" "$entries_file"; then
  stop "Unsigned .ipa is missing game .pck" "Expected Payload/${app_dir_name}/${export_name}.pck inside $out_ipa."
fi

ls -lh "$out_ipa"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  printf '### Unsigned Release iOS device build\n\n- Target: `%s` (`iphoneos`, arm64)\n- Artifact: `ios-unsigned-ipa` (`%s`)\n' \
    "$export_name" "$(basename "$out_ipa")" >> "$GITHUB_STEP_SUMMARY"
fi
