#!/bin/sh
# full-test.sh - the full test run that counts before a commit, a push and a trial build (ID-1107).
#
# The run records its own pass in `.claude/full-test-passed`, so it counts wherever it ran, in the foreground or
# the background; scripts/check-bash-rules.sh only reads that record. The record carries the time the run STARTED,
# so a file changed while the tests were running makes it stale. A run of only some tests is refused here, and a
# run that failed or did not finish leaves no record.
#
# The whole project's `flutter analyze --fatal-infos` runs first and is recorded the same way in `.claude/analyze-passed`,
# so one command gives both records a commit and a push ask for (ID-1271). An issue ends the run before the tests.
#
#   sh scripts/full-test.sh [--coverage] [--concurrency=N]
#
# The whole output is in `.claude/testing/logs/full-test.log`; the failures and the last lines are printed.
# shellcheck source=scripts/times-lib.sh
. "$(dirname "$0")/times-lib.sh"
full_began=$(date +%s)
for a in "$@"; do
  case "$a" in
    --coverage | --concurrency=[0-9]*) ;;
    *)
      echo "full-test.sh runs the whole suite, so '$a' is not allowed. For some of it, run flutter test." >&2
      exit 2
      ;;
  esac
done

root=$(git rev-parse --show-toplevel 2> /dev/null) || exit 2
guard=$(cd "$(dirname "$0")" && pwd)/full-test-guard.sh
cd "$root" || exit 2
mkdir -p .claude/testing/logs
log=.claude/testing/logs/full-test.log
marker=.claude/full-test-passed
stamp=.claude/full-test-started.$$
rm -f "$marker"

# Stopping this script doesn't stop Flutter, so a guard does it (ID-1250). Each Flutter run has a file here while it goes;
# the folder is taken away at the end only when it is empty, so a run that is left over is still the guard's to end.
going=$PWD/.claude/full-test.run.$$
mkdir -p "$going"
trap 'rmdir "$going" 2> /dev/null' EXIT
# From a subshell that ends at once: started directly, the guard was stopped with this script (seen 2026-12-27).
(sh "$guard" "$$" "$going" "$PWD/$stamp" > /dev/null 2>&1 < /dev/null &)

# What the check of every screen covers, as one number: the app, its packages and pictures, and the picture test with what it
# reads. The version is left out of pubspec.yaml, since every build changes it. Nothing when it can't be worked out.
fits_passed=.claude/fits-passed
drawn_digest() {
  {
    git ls-files -co --exclude-standard -- lib assets pubspec.lock test/release ':(glob)test/*.dart' | sort -u | while IFS= read -r f; do
      [ -f "$f" ] && printf '%s ' "$f" && git hash-object -- "$f"
    done
    grep -v '^version:' pubspec.yaml
  } 2> /dev/null | git hash-object --stdin 2> /dev/null
}

# run_flutter FILE ARGS...: flutter ARGS, its output in FILE, known to the guard until it ends.
run_flutter() {
  out=$1
  shift
  flutter "$@" > "$out" 2>&1 &
  p=$!
  : > "$going/$p"
  wait "$p"
  ended=$?
  rm -f "$going/$p"
  return "$ended"
}

# Before the stamp: pub get may rewrite pubspec.lock, which would make the run's own record stale.
if ! run_flutter "$log" pub get; then
  tail -20 "$log"
  echo "full-test.sh: flutter pub get failed, so nothing was run or recorded." >&2
  exit 1
fi

# With coverage, branch data too, for the guard and watchdog files' floors (ID-719).
branches=
case " $* " in *" --coverage "*) branches=--branch-coverage ;; esac
: > "$stamp"
rm -f .claude/analyze-passed
if ! run_flutter "$log" analyze --fatal-infos --no-pub || ! grep -q 'No issues found!' "$log"; then
  rm -f "$stamp"
  tail -20 "$log"
  echo "full-test.sh: flutter analyze --fatal-infos did not pass, so no test was run and nothing was recorded." >&2
  exit 1
fi
touch -r "$stamp" .claude/analyze-passed
run_flutter "$log" test --no-pub "$@" $branches
status=$?

if [ "$status" -eq 0 ] && grep -q 'All tests passed!' "$log" && ! grep -q ' \[E\]' "$log"; then
  # The release scripts' Python tests, which CI runs too (ID-1123): a failure here was first seen after a push.
  if ls scripts/tests/test_*.py > /dev/null 2>&1; then
    # Windows can have a `python3` that only opens the Store, so the one that runs is the one used.
    py=
    for p in python3 python; do
      if "$p" -c '' > /dev/null 2>&1; then py=$p; break; fi
    done
    if [ -z "$py" ] || ! "$py" -m unittest discover -s scripts/tests -t scripts -p 'test_*.py' >> "$log" 2>&1; then
      rm -f "$stamp"
      grep -E '^(ERROR|FAIL):' "$log" | head -30
      tail -5 "$log"
      echo "full-test.sh: not recorded, the Python tests in scripts/tests/ did not pass. The whole output is in $log." >&2
      exit 1
    fi
  fi
  if [ -n "$branches" ] && [ -f scripts/branch_floors.py ]; then
    py=
    for p in python3 python; do
      if "$p" -c '' > /dev/null 2>&1; then py=$p; break; fi
    done
    if [ -z "$py" ] || ! "$py" scripts/branch_floors.py coverage/lcov.info >> "$log" 2>&1; then
      rm -f "$stamp"
      grep '^FAIL:' "$log"
      echo "full-test.sh: not recorded, a guard or watchdog file is under its branch floor (scripts/branch_floors.py)." >&2
      exit 1
    fi
  fi
  # Every screen, popup and router state in every language, at the pictures' own width and on phones 320, 360 and 412 wide,
  # for text cut off and characters the fonts can't draw (ID-1158, ID-1232). The picture test builds them and draws nothing;
  # it needs the fonts a Windows or macOS machine has, and says it skipped where they aren't. The languages run side by side.
  # Left out, and said, while nothing that draws a screen has changed since it last passed (ID-1311).
  drawn=$(drawn_digest)
  if [ -f test/release/readme_screenshots_test.dart ] && [ -n "$drawn" ] && [ "$drawn" = "$(cat "$fits_passed" 2> /dev/null)" ]; then
    echo "full-test.sh: the screens were not checked again: nothing that draws one has changed since that check last passed."
  elif [ -f test/release/readme_screenshots_test.dart ]; then
    rm -f "$log".fit.* "$fits_passed"
    unchecked=
    fits=
    for arb in lib/l10n/app_*.arb; do
      code=${arb##*app_}
      code=${code%.arb}
      for width in 0 320 360 412; do
        run_flutter "$log.fit.$code.$width" test --no-pub --dart-define=README_SHOT=true "--dart-define=FIT_LANGUAGE=$code" "--dart-define=MOCK_WIDTH=$width" test/release/readme_screenshots_test.dart
      done &
      fits="$fits $!"
    done
    # Each language by number: a plain wait would wait for the guard, which waits for this script.
    wait $fits
    cut=
    for arb in lib/l10n/app_*.arb; do
      code=${arb##*app_}
      code=${code%.arb}
      for width in 0 320 360 412; do
        fit=$log.fit.$code.$width
        cat "$fit" >> "$log"
        if grep -q 'All tests skipped' "$fit"; then
          echo "full-test.sh: the screens were not checked in '$code': the fonts the picture test needs are not on this machine."
          unchecked=1
        elif ! grep -q 'All tests passed!' "$fit"; then
          echo "In '$code' at width $width (0 is the pictures' own):"
          grep -E ' \[E\]|missing characters:|clipped:|cropped:|overflowed by' "$fit" | head -10
          cut=1
        fi
      done
    done
    rm -f "$log".fit.*
    if [ -n "$cut" ]; then
      rm -f "$stamp"
      echo "full-test.sh: not recorded, the screens above did not pass. The whole output is in $log." >&2
      exit 1
    fi
    # Not when a file changed while they were being built.
    if [ -z "$unchecked" ] && [ -n "$drawn" ] && [ "$drawn" = "$(drawn_digest)" ]; then printf '%s\n' "$drawn" > "$fits_passed"; fi
  fi
  mv "$stamp" "$marker"
  note_time "Full tests" "$full_began" passed
  tail -3 "$log"
  echo "full-test.sh: passed, and recorded from when it started."
  exit 0
fi

rm -f "$stamp"
grep ' \[E\]' "$log" | head -30
tail -5 "$log"
echo "full-test.sh: not recorded (flutter test exit $status). The whole output is in $log." >&2
exit 1
