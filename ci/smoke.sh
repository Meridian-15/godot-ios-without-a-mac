#!/bin/bash
# Checks the Godot game directly on macOS because Godot 4.8's stock iOS template
# lacks an arm64 simulator slice on Apple silicon (issues #118161 and #122379).
# Runs the game windowed for ~2 seconds and captures ci-out/game.png via
# get_viewport().get_texture().get_image() when a display is available, falling back
# to a headless GDScript smoke check if the runner cannot render a window.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

if [ ! -x "$GODOT_BIN" ]; then
  stop "Godot executable not found" "Run ci/godot.sh before ci/smoke.sh."
fi

mkdir -p "$OUT_DIR"
out_abs="$(cd "$OUT_DIR" && pwd)"
png_path="$out_abs/game.png"
work="$(mktemp -d "$TEMP/godot-smoke-$RUN.XXXXXX")"
trap 'rm -rf "${work:?}"' EXIT

run_with_timeout() {
  local limit="$1" log_file="$2"
  shift 2
  local pid='' elapsed=0 rc=0
  "$@" >"$log_file" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$elapsed" -ge "$limit" ]; then
      kill -TERM "$pid" 2>/dev/null || true
      sleep 2
      kill -KILL "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
      return 124
    fi
    sleep 1
    elapsed=$((elapsed + 1))
  done
  wait "$pid" || rc=$?
  return "$rc"
}

echo "=== Importing Godot project resources ==="
import_log="$work/import.log"
run_with_timeout 60 "$import_log" "$GODOT_BIN" --headless --path . --import || true
tail -n 15 "$import_log" || true

rm -f "$png_path"
has_screenshot=false
smoke_passed=false

echo "=== Running game on macOS for screenshot and loop check ==="
win_log="$work/windowed.log"
if run_with_timeout 45 "$win_log" \
  "$GODOT_BIN" --path . --windowed --resolution 390x844 --audio-driver Dummy \
  -- "--ci-smoke=$png_path"; then
  cat "$win_log"
  if grep -q "CI_SMOKE_OK" "$win_log"; then
    smoke_passed=true
    if [ -s "$png_path" ] && check_png_rendered "$png_path"; then
      has_screenshot=true
      echo "Captured rendered game screenshot: $OUT_DIR/game.png"
      ls -lh "$png_path"
    else
      echo "Windowed run passed, but no rendered screenshot was saved on this runner."
      rm -f "$png_path"
    fi
  fi
else
  echo "Windowed run did not finish cleanly (normal on headless Macs); log tail:"
  tail -n 25 "$win_log" || true
  rm -f "$png_path"
fi

if [ "$smoke_passed" != true ]; then
  echo "=== Falling back to headless GDScript smoke check ==="
  head_log="$work/headless.log"
  if ! run_with_timeout 45 "$head_log" \
    "$GODOT_BIN" --headless --path . -- --ci-smoke; then
    cat "$head_log" >&2 || true
    stop "Godot smoke check failed" "The game exited with an error during the 2-second smoke check."
  fi
  cat "$head_log"
  if ! grep -q "CI_SMOKE_OK" "$head_log"; then
    stop "Godot smoke check did not confirm loop progress" "Expected CI_SMOKE_OK from main.gd after 2 seconds."
  fi
  smoke_passed=true
fi

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  echo "has_screenshot=$has_screenshot" >> "$GITHUB_OUTPUT"
fi

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  if [ "$has_screenshot" = true ]; then
    printf '### Game smoke check (macOS)\n\n- Scene loop verified for 2+ seconds (`CI_SMOKE_OK`)\n- Screenshot saved via `get_viewport().get_texture().get_image()` (`godot-game-screenshot`)\n' >> "$GITHUB_STEP_SUMMARY"
  else
    printf '### Game smoke check (headless fallback)\n\n- Scene loop verified for 2+ seconds (`CI_SMOKE_OK`)\n- No window screenshot available on this runner\n' >> "$GITHUB_STEP_SUMMARY"
  fi
fi
