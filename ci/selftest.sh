#!/bin/bash
# Fast offline checks for scripts, Godot 4.8 project files, export_presets.cfg parsing,
# SHA-512 verification, PNG rendering check, Xcode version selection, and mocked archive flow.
# Needs no Godot download, no Xcode build, and no Apple account. Runs on Linux or macOS.
set -euo pipefail

cd "$(dirname "$0")/.."
passed=0

ok() {
  passed=$((passed + 1))
  printf 'PASS: %s\n' "$1"
}

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# 1. Shell syntax check and executable bits on every script.
for s in ci/*.sh; do
  bash -n "$s" || fail "bash -n $s"
  if [ "$(basename "$s")" != "common.sh" ]; then
    [ -x "$s" ] || fail "$s is not executable"
  fi
done
ok "bash -n and executable permissions on all ci/*.sh scripts"

# 2. Godot project layout (text files only, required iOS export settings and smoke hook).
for f in project.godot icon.svg main.tscn main.gd export_presets.cfg LICENSE README.md; do
  [ -s "$f" ] || fail "missing or empty $f"
done
grep -q 'textures/vram_compression/import_etc2_astc=true' project.godot || fail "project.godot missing import_etc2_astc=true"
grep -q 'config/icon="res://icon.svg"' project.godot || fail "project.godot missing config/icon"
grep -q 'config/version=' project.godot || fail "project.godot missing config/version"
grep -q 'application/export_project_only=true' export_presets.cfg || fail "export_presets.cfg missing export_project_only=true"
grep -q 'icons/icon_1024x1024="res://icon.svg"' export_presets.cfg || fail "export_presets.cfg missing icons/icon_1024x1024"
grep -q 'CI_SMOKE_OK' main.gd || fail "main.gd missing CI_SMOKE_OK hook"
grep -q '_ci_distance' main.gd || fail "main.gd missing cumulative travel distance check"
grep -q 'get_viewport().get_texture()' main.gd || fail "main.gd missing viewport screenshot capture"
ok "Godot 4.8 project files, iOS preset fields, and CI smoke hook"

# 3. godot_meta parsing and overrides.
# shellcheck source=ci/common.sh
. ci/common.sh
[ "$(godot_meta project_name)" = "OrbitTap" ] || fail "project_name mismatch: $(godot_meta project_name)"
[ "$(godot_meta config_icon)" = "res://icon.svg" ] || fail "config_icon mismatch"
[ "$(godot_meta import_etc2_astc)" = "true" ] || fail "import_etc2_astc mismatch"
[ "$(godot_meta preset_name)" = "iOS" ] || fail "preset_name mismatch"
[ "$(godot_meta bundle_id)" = "com.example.orbittap" ] || fail "bundle_id mismatch"
[ "$(godot_meta team_id)" = "0000000000" ] || fail "team_id mismatch"
[ "$(godot_meta short_version)" = "1.0.0" ] || fail "short_version mismatch"
[ "$(godot_meta version)" = "1" ] || fail "version mismatch"
[ "$(godot_meta export_project_only)" = "true" ] || fail "export_project_only mismatch"
[ "$(godot_meta export_name)" = "OrbitTap" ] || fail "export_name mismatch"
[ "$(godot_meta xcodeproj)" = "ci-out/xcode/OrbitTap.xcodeproj" ] || fail "xcodeproj mismatch"
[ "$(CI_BUNDLE_ID="org.custom.game" godot_meta bundle_id)" = "org.custom.game" ] || fail "CI_BUNDLE_ID override mismatch"
ok "godot_meta parsing and overrides"

# 4. SHA-512 verification passes on matching digest and rejects mismatch.
printf 'godot-test-payload' > "$tmp/sample.bin"
good_sha="$(python3 -c 'import hashlib,sys; print(hashlib.sha512(open(sys.argv[1],"rb").read()).hexdigest())' "$tmp/sample.bin")"
verify_sha512 "$tmp/sample.bin" "$good_sha"
if (verify_sha512 "$tmp/sample.bin" "00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000" >/dev/null 2>&1); then
  fail "verify_sha512 accepted a mismatched digest"
fi
ok "verify_sha512 validates matching digests and rejects mismatches"

# 5. check_png_rendered accepts multi-color PNGs and rejects solid-color or invalid PNGs.
python3 - "$tmp/rendered.png" "$tmp/blank.png" <<'PY'
import struct, sys, zlib

def write_png(path, w, h, pixel_fn):
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        for x in range(w):
            raw.extend(pixel_fn(x, y))
    def chunk(ctype, data):
        return struct.pack(">I", len(data)) + ctype + data + struct.pack(">I", zlib.crc32(ctype + data) & 0xFFFFFFFF)
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    idat = zlib.compress(bytes(raw))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b""))

write_png(sys.argv[1], 40, 40, lambda x, y: (x * 6 % 256, y * 6 % 256, (x + y) * 3 % 256))
write_png(sys.argv[2], 40, 40, lambda x, y: (15, 23, 42))
PY
check_png_rendered "$tmp/rendered.png" || fail "check_png_rendered rejected a multi-color PNG"
if check_png_rendered "$tmp/blank.png"; then
  fail "check_png_rendered accepted a single-color PNG"
fi
ok "check_png_rendered distinguishes rendered frames from blank images"

# 6. find_app_bundle skips runner bundles and handles spaces.
mkdir -p "$tmp/products/My Game.app" "$tmp/products/Tests-Runner.app"
found_app="$(find_app_bundle "$tmp/products" "Other")"
[ "$found_app" = "$tmp/products/My Game.app" ] || fail "find_app_bundle failed: $found_app"
ok "find_app_bundle ignores runner bundles and handles spaced names"

# 7. ci/secrets.sh fails clearly when secrets are missing and never echoes values.
out="$(env -i PATH="$PATH" HOME="$HOME" bash ci/secrets.sh 2>&1 || true)"
case "$out" in
  *"CERTIFICATE_P12"*"CERTIFICATE_PASSWORD"*"PROVISIONING_PROFILE"*) ;;
  *) fail "ci/secrets.sh did not name all 3 signing secrets: $out" ;;
esac
out_up="$(env -i PATH="$PATH" HOME="$HOME" CERTIFICATE_P12=x CERTIFICATE_PASSWORD=supersecret-val PROVISIONING_PROFILE=z bash ci/secrets.sh upload 2>&1 || true)"
case "$out_up" in
  *"APP_STORE_KEY"*"APP_STORE_KEY_ID"*"APP_STORE_ISSUER_ID"*) ;;
  *) fail "ci/secrets.sh upload did not name all 3 upload secrets: $out_up" ;;
esac
case "$out_up" in
  *"supersecret-val"*) fail "ci/secrets.sh echoed a secret value" ;;
esac
ok "ci/secrets.sh missing-secret checks and zero secret leakage"

# 8. ci/upload.sh rejects base64-encoded .p8 keys and strips Windows CRLF.
up_repo="$tmp/upload-repo"
mkdir -p "$up_repo/ci-out/ipa" "$up_repo/mockbin"
echo "dummy-ipa" > "$up_repo/ci-out/ipa/App.ipa"
cat > "$up_repo/mockbin/xcrun" <<'MOCK'
#!/bin/bash
set -euo pipefail
[ "$1" = "altool" ] && [ "$2" = "--upload-package" ]
key_file="$API_PRIVATE_KEYS_DIR/AuthKey_ABC1234567.p8"
[ -f "$key_file" ]
! grep -q $'\r' "$key_file"
grep -q 'BEGIN PRIVATE KEY' "$key_file"
MOCK
chmod +x "$up_repo/mockbin/xcrun"
if (cd "$up_repo" && PATH="$up_repo/mockbin:$PATH" APP_STORE_KEY="LS0tLS1CRUdJTiBQUklWQVRFIEtFWS0tLS0t" APP_STORE_KEY_ID="ABC1234567" APP_STORE_ISSUER_ID="00000000-0000-0000-0000-000000000000" bash "$OLDPWD/ci/upload.sh" >/dev/null 2>&1); then
  fail "ci/upload.sh accepted base64-encoded APP_STORE_KEY"
fi
(cd "$up_repo" && PATH="$up_repo/mockbin:$PATH" APP_STORE_KEY=$'-----BEGIN PRIVATE KEY-----\r\nTESTKEY\r\n-----END PRIVATE KEY-----\r' APP_STORE_KEY_ID=" ABC1234567 " APP_STORE_ISSUER_ID=" 00000000-0000-0000-0000-000000000000 " bash "$OLDPWD/ci/upload.sh" >/dev/null)
ok "ci/upload.sh rejects base64 .p8 input and strips CRLF/whitespace"

# 9. macOS-specific checks: ci/xcode.sh and mocked ci/archive.sh against Godot-shaped pbxproj.
if command -v plutil >/dev/null 2>&1; then
  xc_dir="$tmp/apps"
  make_xcode() {
    local name="$1" ver="$2"
    mkdir -p "$xc_dir/$name/Contents/Developer"
    cat > "$xc_dir/$name/Contents/version.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleShortVersionString</key><string>$ver</string></dict></plist>
PLIST
  }

  make_xcode "Xcode_27.1.app" "27.1"
  make_xcode "Xcode_27.2.app" "27.2"
  make_xcode "Xcode_27.3_Release_Candidate.app" "27.3"
  ln -s "$xc_dir/Xcode_27.3_Release_Candidate.app" "$xc_dir/Xcode_27.3.app"

  picked="$(CI_APPLICATIONS="$xc_dir" bash ci/xcode.sh 27)"
  case "$picked" in
    *"Selected Xcode 27.2"*) ;;
    *) fail "ci/xcode.sh 27 did not skip RC and pick 27.2: $picked" ;;
  esac

  if CI_APPLICATIONS="$xc_dir" bash ci/xcode.sh 28 >/dev/null 2>&1; then
    fail "ci/xcode.sh 28 should fail when Xcode 28 is absent"
  fi
  ok "ci/xcode.sh skips Release Candidate symlink and picks finished 27.2"

  arch_repo="$tmp/repo"
  mkdir -p "$arch_repo/ci" "$arch_repo/ci-out/xcode/OrbitTap.xcodeproj" "$arch_repo/mockbin"
  cp ci/common.sh ci/archive.sh "$arch_repo/ci/"
  cp project.godot export_presets.cfg "$arch_repo/"

  cat > "$arch_repo/ci-out/xcode/OrbitTap.xcodeproj/project.pbxproj" <<'PBX'
// !$*UTF8*$!
{
	archiveVersion = 1;
	classes = {
	};
	objectVersion = 46;
	objects = {
		D0BCFE2C18AEBDA2004A7AAE /* Project object */ = {
			isa = PBXProject;
			attributes = {
				TargetAttributes = {
					D0BCFE3318AEBDA2004A7AAE = {
						SystemCapabilities = {
							com.apple.Push = {
								enabled = 0;
							};
						};
						DevelopmentTeam = 0000000000;
						LastSwiftMigration = 1250;
						ProvisioningStyle = Automatic;
					};
				};
			};
			targets = (
				D0BCFE3318AEBDA2004A7AAE /* OrbitTap */,
			);
		};
		D0BCFE3318AEBDA2004A7AAE /* OrbitTap */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = D0BCFE7118AEBDA3004A7AAE;
			name = "OrbitTap";
			productType = "com.apple.product-type.application";
		};
		D0BCFE7118AEBDA3004A7AAE = {
			isa = XCConfigurationList;
			buildConfigurations = (
				D0BCFE7218AEBDA3004A7AAE,
				D0BCFE7318AEBDA3004A7AAE,
			);
		};
		D0BCFE7218AEBDA3004A7AAE /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				CODE_SIGN_STYLE = "Automatic";
				DEVELOPMENT_TEAM = 0000000000;
				PRODUCT_BUNDLE_IDENTIFIER = com.example.orbittap;
			};
			name = Debug;
		};
		D0BCFE7318AEBDA3004A7AAE /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				CODE_SIGN_IDENTITY = "Apple Development";
				CODE_SIGN_STYLE = "Automatic";
				CURRENT_PROJECT_VERSION = 1;
				DEVELOPMENT_TEAM = 0000000000;
				MARKETING_VERSION = 1.0.0;
				PRODUCT_BUNDLE_IDENTIFIER = com.example.orbittap;
				PROVISIONING_PROFILE = "";
				PROVISIONING_PROFILE_SPECIFIER = "";
			};
			name = Release;
		};
	};
	rootObject = D0BCFE2C18AEBDA2004A7AAE;
}
PBX

  cp "$arch_repo/ci-out/xcode/OrbitTap.xcodeproj/project.pbxproj" "$tmp/pbx.before"

  cat > "$arch_repo/mockbin/xcodebuild" <<'MOCK'
#!/bin/bash
set -euo pipefail
mode="$1"
shift
archive_path="" export_path="" export_plist="" scheme=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -archivePath) archive_path="$2"; shift 2 ;;
    -exportPath) export_path="$2"; shift 2 ;;
    -exportOptionsPlist) export_plist="$2"; shift 2 ;;
    -scheme) scheme="$2"; shift 2 ;;
    *) shift ;;
  esac
done
pbx="ci-out/xcode/OrbitTap.xcodeproj/project.pbxproj"
if [ "$mode" = "archive" ]; then
  [ "$scheme" = "OrbitTap" ] || { echo "bad scheme: $scheme" >&2; exit 1; }
  grep -q 'ProvisioningStyle = Manual;' "$pbx"
  grep -q 'DevelopmentTeam = TEAM123456;' "$pbx"
  grep -q 'CODE_SIGN_STYLE = Manual;' "$pbx"
  grep -q 'CURRENT_PROJECT_VERSION = "42";' "$pbx"
  grep -q 'PROVISIONING_PROFILE = "11111111-2222-3333-4444-555555555555";' "$pbx"
  grep -q 'PROVISIONING_PROFILE_SPECIFIER = "11111111-2222-3333-4444-555555555555";' "$pbx"
  mkdir -p "$archive_path/dSYMs"
  echo "dummy-dsym" > "$archive_path/dSYMs/OrbitTap.app.dSYM"
elif [ "$mode" = "-exportArchive" ]; then
  [ "$(plutil -extract "provisioningProfiles.com\.custom\.orbittap" raw "$export_plist")" = "11111111-2222-3333-4444-555555555555" ]
  mkdir -p "$export_path"
  echo "dummy-ipa" > "$export_path/OrbitTap.ipa"
fi
MOCK
  chmod +x "$arch_repo/mockbin/xcodebuild"

  if (cd "$arch_repo" && SIGN_IDENTITY=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA SIGN_TEAM=TEAM123456 SIGN_PROFILE=11111111-2222-3333-4444-555555555555 SIGN_BUNDLE_ID=com.custom.orbittap SIGN_METHOD=app-store-connect CI_BUILD_NUMBER=1.2.3.4 bash ci/archive.sh >/dev/null 2>&1); then
    fail "ci/archive.sh accepted 4-part CFBundleVersion"
  fi

  (cd "$arch_repo" && PATH="$arch_repo/mockbin:$PATH" SIGN_IDENTITY=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA SIGN_TEAM=TEAM123456 SIGN_PROFILE=11111111-2222-3333-4444-555555555555 SIGN_BUNDLE_ID=com.custom.orbittap SIGN_METHOD=app-store-connect CI_BUILD_NUMBER=42 bash ci/archive.sh >/dev/null)
  [ -s "$arch_repo/ci-out/ipa/App.ipa" ] || fail "ci/archive.sh did not produce App.ipa"
  [ -s "$arch_repo/ci-out/ipa/dSYMs.zip" ] || fail "ci/archive.sh did not produce dSYMs.zip"
  cmp -s "$tmp/pbx.before" "$arch_repo/ci-out/xcode/OrbitTap.xcodeproj/project.pbxproj" || fail "ci/archive.sh did not restore project.pbxproj"
  ok "ci/archive.sh mocked archive, Godot TargetAttributes + Release patch, and restore"

  # 9b. Mocked ci/export.sh fails loudly when Info.plist is missing and passes when complete.
  exp_repo="$tmp/exp-repo"
  mkdir -p "$exp_repo/ci" "$exp_repo/.godot/imported" "$exp_repo/mockbin"
  cp ci/common.sh ci/export.sh "$exp_repo/ci/"
  cp project.godot export_presets.cfg "$exp_repo/"
  cat > "$exp_repo/mockbin/godot" <<'MOCK'
#!/bin/bash
set -euo pipefail
out_ipa=""
for out_ipa in "$@"; do :; done
out_dir="$(dirname "$out_ipa")"
mkdir -p "$out_dir/OrbitTap.xcodeproj" "$out_dir/OrbitTap/Images.xcassets/AppIcon.appiconset"
printf '// !$*UTF8*$!\n{\n\tobjects = {};\n}\n' > "$out_dir/OrbitTap.xcodeproj/project.pbxproj"
printf '%s' "${MOCK_PCK:-pck-bytes}" > "$out_dir/OrbitTap.pck"
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16; do
  printf 'png' > "$out_dir/OrbitTap/Images.xcassets/AppIcon.appiconset/Icon-$i.png"
done
if [ "${MOCK_OMIT_PLIST:-0}" != "1" ]; then
  printf '<plist><dict><key>UIApplicationSceneManifest</key><dict/></dict></plist>\n' > "$out_dir/OrbitTap/OrbitTap-Info.plist"
fi
MOCK
  chmod +x "$exp_repo/mockbin/godot"
  if (cd "$exp_repo" && MOCK_OMIT_PLIST=1 CI_GODOT_BIN="$exp_repo/mockbin/godot" bash ci/export.sh >/dev/null 2>&1); then
    fail "ci/export.sh passed without Info.plist"
  fi
  if (cd "$exp_repo" && MOCK_PCK='res://ci-out/game.png.import' CI_GODOT_BIN="$exp_repo/mockbin/godot" bash ci/export.sh >/dev/null 2>&1); then
    fail "ci/export.sh passed with CI files inside the .pck"
  fi
  (cd "$exp_repo" && CI_GODOT_BIN="$exp_repo/mockbin/godot" bash ci/export.sh >/dev/null)
  [ -f "$exp_repo/ci-out/.gdignore" ] || fail "ci/export.sh did not hide ci-out from Godot"
  [ -f docs/.gdignore ] || fail "docs/.gdignore is missing, so Godot would pack docs/ into the game"
  ok "ci/export.sh rejects missing Info.plist and CI files inside the .pck, and verifies icons and UIApplicationSceneManifest"

  # 9c. Mocked ci/build-unsigned.sh fails loudly when .pck or arm64 binary is missing, passes when complete.
  uns_repo="$tmp/uns-repo"
  mkdir -p "$uns_repo/ci" "$uns_repo/ci-out/xcode/OrbitTap.xcodeproj" "$uns_repo/mockbin"
  cp ci/common.sh ci/build-unsigned.sh "$uns_repo/ci/"
  cp project.godot export_presets.cfg "$uns_repo/"
  cat > "$uns_repo/mockbin/xcodebuild" <<'MOCK'
#!/bin/bash
set -euo pipefail
dd=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -derivedDataPath) dd="$2"; shift 2 ;;
    *) shift ;;
  esac
done
app="$dd/Build/Products/Release-iphoneos/OrbitTap.app"
mkdir -p "$app"
printf '<plist/>' > "$app/Info.plist"
if [ "${MOCK_OMIT_BIN:-0}" != "1" ]; then
  printf '#!/bin/sh\n' > "$app/OrbitTap"
  chmod +x "$app/OrbitTap"
fi
if [ "${MOCK_OMIT_PCK:-0}" != "1" ]; then
  printf 'game-pck' > "$app/OrbitTap.pck"
fi
MOCK
  cat > "$uns_repo/mockbin/file" <<'MOCK'
#!/bin/bash
if [ "${MOCK_BAD_ARCH:-0}" = "1" ]; then
  echo "$1: Mach-O 64-bit executable x86_64"
else
  echo "$1: Mach-O 64-bit executable arm64"
fi
MOCK
  chmod +x "$uns_repo/mockbin/xcodebuild" "$uns_repo/mockbin/file"
  if (cd "$uns_repo" && PATH="$uns_repo/mockbin:$PATH" MOCK_OMIT_PCK=1 bash ci/build-unsigned.sh >/dev/null 2>&1); then
    fail "ci/build-unsigned.sh passed without game .pck"
  fi
  if (cd "$uns_repo" && PATH="$uns_repo/mockbin:$PATH" MOCK_OMIT_BIN=1 bash ci/build-unsigned.sh >/dev/null 2>&1); then
    fail "ci/build-unsigned.sh passed without compiled binary"
  fi
  if (cd "$uns_repo" && PATH="$uns_repo/mockbin:$PATH" MOCK_BAD_ARCH=1 bash ci/build-unsigned.sh >/dev/null 2>&1); then
    fail "ci/build-unsigned.sh passed with non-arm64 binary"
  fi
  (cd "$uns_repo" && PATH="$uns_repo/mockbin:$PATH" bash ci/build-unsigned.sh >/dev/null)
  [ -s "$uns_repo/ci-out/OrbitTap-unsigned.ipa" ] || fail "ci/build-unsigned.sh did not create OrbitTap-unsigned.ipa"
  ok "ci/build-unsigned.sh verifies arm64 binary, bundled .pck, Info.plist, and .ipa zip entries"
fi

# 10. Workflows use minimal permissions and reference existing scripts.
python3 - <<'PY'
import os, re
for wf in (".github/workflows/ios.yml", ".github/workflows/scripts.yml"):
    with open(wf, encoding="utf-8") as f:
        text = f.read()
    assert "permissions:\n  contents: read" in text, f"{wf} missing minimal contents: read permission"
    for match in re.findall(r"\bci/[a-z0-9_-]+\.sh\b", text):
        assert os.path.isfile(match), f"Workflow {wf} references missing script {match}"
PY
ok "workflow permissions and script references verified"

echo "All $passed offline checks passed."
