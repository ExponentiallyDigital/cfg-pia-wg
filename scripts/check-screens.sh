#!/bin/sh
# check-screens.sh - the text on only the screens or pop-ups that changed, in every language on narrow phones (ID-1311).
#
#   sh scripts/check-screens.sh NAME...
#
# A NAME is part of a picture's name in test/release/readme_screenshots_test.dart, such as 06.05 or 04.6-dns, or a set of
# pop-ups: `popups`, `confirm_popups` or `settings_popups`, for the test/widgets/*_fit_test.dart of that name. Each screen is
# built in all of the app's languages at 320, 360 and 412 wide, for text cut off and characters the fonts can't draw, and
# nothing is drawn or recorded. A name that matches nothing stops it before any language is checked, so a mistyped one can't pass.
#
# On 2026-12-29 every screen was checked after a change to two pop-ups, which that check doesn't open. It is still made, once
# before a commit, by scripts/full-test.sh.
root=$(git rev-parse --show-toplevel 2> /dev/null) || exit 2
cd "$root" || exit 2
[ $# -gt 0 ] || { echo "usage: sh scripts/check-screens.sh NAME..." >&2; exit 2; }
PICTURES=test/release/readme_screenshots_test.dart
out=$(mktemp -d) || exit 2
trap 'rm -rf "$out"' EXIT

known() {
  echo "The screens: $(grep -oE "'([0-9]{2}\.[0-9A-Za-z._-]+\.png|install-helper-programs\.png|tablet [0-9][^']*)'" "$PICTURES" | tr -d "'" | sort -u | tr '\n' ',' | sed 's/,/, /g')"
  echo "The pop-ups: $(ls test/widgets/*popups_fit_test.dart 2> /dev/null | sed 's|.*/||; s|_fit_test\.dart||' | tr '\n' ' ')"
}

# screens LANGUAGE WIDTH FILE NAME...: the picture test for the screens named, its output in FILE. Each name goes on the file's
# own address, since Flutter runs through cmd on Windows, which takes the | of a joined --name for a pipe.
screens() {
  s_language=$1
  s_width=$2
  s_file=$3
  shift 3
  for s_name in "$@"; do
    set -- "$@" "$PICTURES?name=$s_name"
    shift
  done
  flutter test --no-pub --dart-define=README_SHOT=true "--dart-define=FIT_LANGUAGE=$s_language" "--dart-define=MOCK_WIDTH=$s_width" "$@" > "$s_file" 2>&1
}

# Every name first, so nothing is checked for part of what was asked.
popups=
n=0
for name in "$@"; do
  if [ -f "test/widgets/${name}_fit_test.dart" ]; then
    popups="$popups test/widgets/${name}_fit_test.dart"
    continue
  fi
  n=$((n + 1))
  case "$name" in
    *[!A-Za-z0-9._:\ -]* | '') : > "$out/first.$n" ;;
    *) screens en 360 "$out/first.$n" "$name" ;;
  esac
  if ! grep -qE 'All tests (passed|skipped)|\[E\]' "$out/first.$n"; then
    echo "check-screens.sh: no screen or set of pop-ups is called '$name', so nothing was checked." >&2
    known >&2
    exit 2
  fi
  if grep -q 'All tests skipped' "$out/first.$n"; then
    echo "check-screens.sh: the fonts the picture test needs are not on this machine, so nothing was checked." >&2
    exit 2
  fi
done
# What is left of "$@" is the screens.
for name in "$@"; do
  shift
  [ -f "test/widgets/${name}_fit_test.dart" ] || set -- "$@" "$name"
done
asked="$*$popups"

# The languages side by side, as full-test.sh runs them, each one's widths one after another. All the names go in one run.
running=
if [ $# -gt 0 ]; then
  for arb in lib/l10n/app_*.arb; do
    code=${arb##*app_}
    code=${code%.arb}
    for width in 320 360 412; do screens "$code" "$width" "$out/fit.$code.$width" "$@"; done &
    running="$running $!"
  done
fi
if [ -n "$popups" ]; then
  # shellcheck disable=SC2086 # one path a word
  flutter test --no-pub $popups > "$out/fit.every.popups" 2>&1 &
  running="$running $!"
fi
# shellcheck disable=SC2086 # one process a word
wait $running

bad=
count=0
for fit in "$out"/fit.*; do
  count=$((count + 1))
  grep -q 'All tests passed!' "$fit" && continue
  bad=1
  echo "In ${fit##*/fit.}:"
  grep -E ' \[E\]|missing characters:|clipped:|cropped:|overflowed by|out of reach|off the screen|Error:' "$fit" | head -10 | grep . ||
    tail -3 "$fit"
done
if [ -n "$bad" ] || [ "$count" -eq 0 ]; then
  echo "check-screens.sh: the above did not pass." >&2
  exit 1
fi
echo "check-screens.sh: $asked passed, $count runs, every language at 320, 360 and 412 wide. The other screens were not checked."
