# shellcheck shell=bash disable=SC2034
# Shared helpers for the Godot iOS CI scripts. Works with macOS bash 3.2 and Linux bash.

OUT_DIR="${CI_OUT:-ci-out}"
KEEP="${CI_KEEP:-${RUNNER_WORKSPACE:-$PWD/$OUT_DIR}/godot-ios}"
TEMP="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
TEMP="${TEMP%/}"
RUN="${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}-${GITHUB_JOB:-job}"
KEYCHAIN="$TEMP/ios-build-$RUN.keychain-db"
PROFILES="${CI_PROFILES:-$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles}"

# Pinned Godot 4.8-stable (released December 10, 2026) and official SHA512-SUMS.txt hashes.
GODOT_VERSION="${GODOT_VERSION:-4.8}"
GODOT_RELEASE="${GODOT_RELEASE:-${GODOT_VERSION}-stable}"
GODOT_MAC_ASSET="Godot_v${GODOT_RELEASE}_macos.arm64.zip"
GODOT_TPL_ASSET="Godot_v${GODOT_RELEASE}_export_templates.tpz"
GODOT_MAC_URL="${CI_GODOT_MAC_URL:-https://github.com/godotengine/godot/releases/download/${GODOT_RELEASE}/${GODOT_MAC_ASSET}}"
GODOT_TPL_URL="${CI_GODOT_TPL_URL:-https://github.com/godotengine/godot/releases/download/${GODOT_RELEASE}/${GODOT_TPL_ASSET}}"
GODOT_MAC_SHA512="${CI_GODOT_MAC_SHA512:-3df1db4f3b3ecfaf9d759166e3129881a3cf88e3c2ad9190cbd6d7831c42826aa13aa468e71d83c27368c6fabd0f5689b6902ce3ce350e60a04ac081ae8991b5}"
GODOT_TPL_SHA512="${CI_GODOT_TPL_SHA512:-1a9f118018565249d83751c9278940b08c1c00bf5c02951a55741a122cefed497fe7178832ec3818b3887f7adab03b0e4f07b0526080325292d2a08679f7e307}"

GODOT_CACHE_DIR="${CI_GODOT_DIR:-$HOME/.cache/godot-ios/$GODOT_RELEASE}"
GODOT_BIN="${CI_GODOT_BIN:-${GODOT_BIN:-$GODOT_CACHE_DIR/Godot.app/Contents/MacOS/Godot}}"
GODOT_TPL_BASE="${CI_GODOT_TPL_BASE:-$HOME/Library/Application Support/Godot/export_templates}"
GODOT_TPL_DIR="$GODOT_TPL_BASE/${GODOT_VERSION}.stable"

stop() {
  local title="$1" text="$2"
  echo "::error title=$title::${text%%$'\n'*}"
  printf '\n%s\n\n%s\n' "$title" "$text" >&2
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    printf '### %s\n\n%s\n' "$title" "$text" >> "$GITHUB_STEP_SUMMARY"
  fi
  exit 1
}

# Makes the output folder and hides it from Godot, which otherwise imports ci-out/game.png
# and packs it into your game's .pck. An empty .gdignore makes Godot skip a folder.
make_out() {
  mkdir -p "$OUT_DIR"
  : > "$OUT_DIR/.gdignore"
}

tell() {
  if [ -n "${GITHUB_ENV:-}" ]; then
    echo "$1=$2" >> "$GITHUB_ENV"
  else
    echo "$1=$2"
  fi
}

# Reads project.godot and export_presets.cfg using Python stdlib only.
# Fields: project_name | config_icon | config_version | import_etc2_astc | preset_name |
#         bundle_id | team_id | short_version | version | export_project_only |
#         export_name | export_dir | xcodeproj | pbxproj | pck | ipa_export_path
godot_meta() {
  local field="$1"
  local proj_file="${CI_PROJECT_GODOT:-project.godot}"
  local presets_file="${CI_EXPORT_PRESETS:-export_presets.cfg}"
  python3 - "$proj_file" "$presets_file" "$field" \
    "${CI_PRESET:-}" "${CI_BUNDLE_ID:-}" "${CI_EXPORT_DIR:-$OUT_DIR/xcode}" <<'PY'
import os, re, sys

proj_path, presets_path, field, override_preset, override_bundle, export_dir = sys.argv[1:7]

def unquote(raw):
    val = raw.strip()
    if len(val) >= 2 and val[0] == '"' and val[-1] == '"':
        return val[1:-1]
    return val

def parse_ini(path):
    sections = {}
    current = None
    if not os.path.isfile(path):
        return sections
    with open(path, "r", encoding="utf-8") as f:
        for raw_line in f:
            line = raw_line.strip()
            if not line or line.startswith(";") or line.startswith("#"):
                continue
            if line.startswith("[") and line.endswith("]"):
                current = line[1:-1].strip()
                sections.setdefault(current, {})
                continue
            if current is not None and "=" in line:
                k, v = line.split("=", 1)
                sections[current][k.strip()] = unquote(v)
    return sections

proj = parse_ini(proj_path)
presets = parse_ini(presets_path)

app_sec = proj.get("application", {})
rend_sec = proj.get("rendering", {})

project_name = app_sec.get("config/name", "")
config_icon = app_sec.get("config/icon", "")
config_version = app_sec.get("config/version", "")
import_etc2 = rend_sec.get("textures/vram_compression/import_etc2_astc", "").lower()

ios_idx = None
preset_keys = sorted(
    [k for k in presets if re.fullmatch(r"preset\.\d+", k)],
    key=lambda k: int(k.split(".")[1]),
)
for key in preset_keys:
    sec = presets[key]
    if override_preset:
        if sec.get("name") == override_preset:
            ios_idx = key
            break
    elif sec.get("platform") == "iOS":
        ios_idx = key
        break

preset_sec = presets.get(ios_idx, {}) if ios_idx else {}
opts_sec = presets.get(f"{ios_idx}.options", {}) if ios_idx else {}

preset_name = override_preset or preset_sec.get("name", "iOS")
bundle_id = override_bundle or opts_sec.get("application/bundle_identifier", "")
team_id = opts_sec.get("application/app_store_team_id", "")
short_version = opts_sec.get("application/short_version", "") or config_version
version = opts_sec.get("application/version", "") or config_version
export_project_only = opts_sec.get("application/export_project_only", "").lower()

raw_export_path = preset_sec.get("export_path", "")
export_name = ""
if raw_export_path:
    base = os.path.basename(raw_export_path)
    if base.lower().endswith(".ipa"):
        base = base[:-4]
    export_name = base
if not export_name:
    export_name = re.sub(r"[^A-Za-z0-9._-]+", "", project_name) or "App"

export_dir = export_dir.rstrip("/")
xcodeproj = f"{export_dir}/{export_name}.xcodeproj"
pbxproj = f"{xcodeproj}/project.pbxproj"
pck = f"{export_dir}/{export_name}.pck"
ipa_export_path = f"{export_dir}/{export_name}.ipa"

values = {
    "project_name": project_name,
    "config_icon": config_icon,
    "config_version": config_version,
    "import_etc2_astc": import_etc2,
    "preset_name": preset_name,
    "bundle_id": bundle_id,
    "team_id": team_id,
    "short_version": short_version,
    "version": version,
    "export_project_only": export_project_only,
    "export_name": export_name,
    "export_dir": export_dir,
    "xcodeproj": xcodeproj,
    "pbxproj": pbxproj,
    "pck": pck,
    "ipa_export_path": ipa_export_path,
}

val = values.get(field, "")
if not val:
    sys.exit(1)
sys.stdout.write(val)
PY
}

# Verifies a file's SHA-512 checksum using shasum (macOS/Linux) or sha512sum.
verify_sha512() {
  local file="$1" expected="$2" actual=''
  if [ ! -f "$file" ]; then
    stop "Checksum file missing" "Expected $file before verifying SHA-512."
  fi
  if command -v shasum >/dev/null 2>&1; then
    actual="$(shasum -a 512 "$file" | awk '{print $1}')"
  elif command -v sha512sum >/dev/null 2>&1; then
    actual="$(sha512sum "$file" | awk '{print $1}')"
  else
    stop "No SHA-512 tool installed" "Neither shasum nor sha512sum is available to verify $file."
  fi
  if [ "$actual" != "$expected" ]; then
    stop "SHA-512 mismatch for $(basename "$file")" "Expected: $expected
Actual:   $actual"
  fi
}

# Returns 0 if a PNG file is valid and has at least 4 distinct RGB colors across its interior.
check_png_rendered() {
  local file="$1"
  [ -s "$file" ] || return 1
  python3 - "$file" <<'PY'
import struct, sys, zlib

with open(sys.argv[1], "rb") as f:
    data = f.read()
if data[:8] != b"\x89PNG\r\n\x1a\n":
    sys.exit(1)

pos = 8
w = h = bit_depth = color_type = 0
idat = bytearray()
while pos + 8 <= len(data):
    length, ctype = struct.unpack(">I4s", data[pos:pos+8])
    chunk = data[pos+8:pos+8+length]
    pos += 12 + length
    if ctype == b"IHDR":
        w, h, bit_depth, color_type = struct.unpack(">IIBB", chunk[:10])
    elif ctype == b"IDAT":
        idat.extend(chunk)
    elif ctype == b"IEND":
        break

if bit_depth != 8 or color_type not in (2, 6) or w < 10 or h < 10:
    sys.exit(1)

bpp = 3 if color_type == 2 else 4
stride = w * bpp
raw = zlib.decompress(bytes(idat))

prev = bytearray(stride)
colors = set()
y_start, y_end = int(h * 0.05), int(h * 0.95)
x_step = max(1, w // 40)
y_step = max(1, (y_end - y_start) // 40)

def paeth(a, b, c):
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    return b if pb <= pc else c

offset = 0
for y in range(h):
    ftype = raw[offset]
    offset += 1
    row = bytearray(raw[offset:offset+stride])
    offset += stride
    if ftype == 1:
        for i in range(bpp, stride):
            row[i] = (row[i] + row[i - bpp]) & 0xFF
    elif ftype == 2:
        for i in range(stride):
            row[i] = (row[i] + prev[i]) & 0xFF
    elif ftype == 3:
        for i in range(stride):
            left = row[i - bpp] if i >= bpp else 0
            row[i] = (row[i] + ((left + prev[i]) >> 1)) & 0xFF
    elif ftype == 4:
        for i in range(stride):
            left = row[i - bpp] if i >= bpp else 0
            up = prev[i]
            up_left = prev[i - bpp] if i >= bpp else 0
            row[i] = (row[i] + paeth(left, up, up_left)) & 0xFF
    if y_start <= y < y_end and (y - y_start) % y_step == 0:
        for x in range(int(w * 0.05), int(w * 0.95), x_step):
            idx = x * bpp
            colors.add((row[idx], row[idx + 1], row[idx + 2]))
            if len(colors) >= 4:
                sys.exit(0)
    prev = row

sys.exit(1)
PY
}

# Finds a single .app bundle inside a directory (handles spaces in app names).
find_app_bundle() {
  local dir="$1" preferred="${2:-}" found='' count=0 candidate=''
  if [ -n "$preferred" ] && [ -d "$dir/$preferred.app" ]; then
    printf '%s' "$dir/$preferred.app"
    return 0
  fi
  if [ ! -d "$dir" ]; then
    return 1
  fi
  while IFS= read -r candidate; do
    [ -n "$candidate" ] || continue
    case "${candidate##*/}" in
      *-Runner.app) continue ;;
    esac
    found="$candidate"
    count=$((count + 1))
  done < <(find "$dir" -maxdepth 1 -mindepth 1 -type d -name '*.app' | sort)
  if [ "$count" -eq 1 ]; then
    printf '%s' "$found"
    return 0
  fi
  return 1
}

listed_keychains() {
  security list-keychains -d user | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//'
}

LIST_LOCK="${TMPDIR:-/tmp}/ios-build-list.lock"
LIST_LOCKED=0
lock_list() {
  local tries=0
  until mkdir "$LIST_LOCK" 2>/dev/null || [ "$tries" -ge 100 ]; do
    tries=$((tries + 1))
    sleep 0.1
  done
  if [ "$tries" -lt 100 ]; then
    LIST_LOCKED=1
  fi
}
unlock_list() {
  if [ "${LIST_LOCKED:-0}" = 1 ]; then
    rmdir "$LIST_LOCK" 2>/dev/null || true
    LIST_LOCKED=0
  fi
}
