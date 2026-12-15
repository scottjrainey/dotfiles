#!/usr/bin/env bash
# Behavior tests for aerospace-chrome-window-detected.
#
# Fakes aerospace, the osascript window-width probe and sleep on PATH
# (tests/aerospace-fakes.sh), so neither AeroSpace nor Chrome is needed.
set -u

# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
# shellcheck source=tests/aerospace-fakes.sh
. "$(dirname "${BASH_SOURCE[0]}")/aerospace-fakes.sh"

SCRIPT="$FM_BIN_DIR/aerospace-chrome-window-detected"
[ -x "$SCRIPT" ] || fail "aerospace-chrome-window-detected is missing or not executable at $SCRIPT"

TMP_ROOT=$(fm_test_tmproot aerospace-chrome-detected) || fail "could not create a temp root"

run() { # <case-dir> <window-id> <args...>
  local dir=$1 id=$2
  shift 2
  AEROSPACE_WINDOW_ID="$id" PATH="$dir/fakebin:$PATH" "$SCRIPT" "$@" > "$dir/out" 2>&1
}

new_case() { # <width>
  local d
  d=$(aerospace_case "$TMP_ROOT")
  printf '%s' "$1" > "$d/width"
  printf '%s\n' "$d"
}

# --- arguments fail closed --------------------------------------------------

d=$(new_case 1200)
run "$d" 42 --help
expect_code 0 $? "--help"
assert_contains "$(cat "$d/out")" "Usage: aerospace-chrome-window-detected" "--help prints usage"
for args in "" "bogus" "float-if-small extra"; do
  # shellcheck disable=SC2086 # word-splitting the arg sets is the point
  run "$d" 42 $args
  expect_code 2 $? "args '$args'"
done
for id in "" "12a" "-1"; do
  run "$d" "$id" float-if-small
  expect_code 2 $? "window id '$id'"
done
[ ! -s "$d/calls" ] || fail "argument errors must not call aerospace"
pass "bad arguments and a missing or non-numeric AEROSPACE_WINDOW_ID exit 2 without acting"

# --- float-if-small ---------------------------------------------------------

d=$(new_case 600)
run "$d" 42 float-if-small
expect_code 0 $? "small window"
assert_contains "$(calls_of "$d")" "layout --window-id 42 floating" "a 600pt window floats"
assert_not_contains "$(calls_of "$d")" "move-node-to-workspace" "a window stays on its workspace"
pass "float-if-small floats a window narrower than 1000pt"

d=$(new_case 1000)
run "$d" 42 float-if-small
expect_code 0 $? "1000pt window"
[ ! -s "$d/calls" ] || fail "a 1000pt window must stay tiled"
d=$(new_case "")
run "$d" 42 float-if-small
expect_code 0 $? "unknown window"
[ ! -s "$d/calls" ] || fail "a window CoreGraphics doesn't know must be left alone"
pass "float-if-small leaves windows at the threshold, or already gone, alone"
