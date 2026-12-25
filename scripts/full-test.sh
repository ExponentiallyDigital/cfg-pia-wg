#!/bin/sh
# full-test.sh - the full test run that counts before a commit, a push and a trial build (ID-1107).
#
# The run records its own pass in `.claude/full-test-passed`, so it counts wherever it ran, in the foreground or
# the background; scripts/check-bash-rules.sh only reads that record. The record carries the time the run STARTED,
# so a file changed while the tests were running makes it stale. A run of only some tests is refused here, and a
# run that failed or did not finish leaves no record.
#
#   sh scripts/full-test.sh [--coverage] [--concurrency=N]
#
# The whole output is in `.claude/full-test.log`; the failures and the last lines are printed.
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
cd "$root" || exit 2
mkdir -p .claude
log=.claude/full-test.log
marker=.claude/full-test-passed
stamp=.claude/full-test-started.$$
rm -f "$marker"

# Before the stamp: pub get may rewrite pubspec.lock, which would make the run's own record stale.
if ! flutter pub get > "$log" 2>&1; then
  tail -20 "$log"
  echo "full-test.sh: flutter pub get failed, so nothing was run or recorded." >&2
  exit 1
fi

: > "$stamp"
flutter test --no-pub "$@" > "$log" 2>&1
status=$?

if [ "$status" -eq 0 ] && grep -q 'All tests passed!' "$log" && ! grep -q ' \[E\]' "$log"; then
  # The release scripts' Python tests, which CI runs too (ID-1123): a failure here was first seen after a push.
  if ls scripts/test_*.py > /dev/null 2>&1; then
    # Windows can have a `python3` that only opens the Store, so the one that runs is the one used.
    py=
    for p in python3 python; do
      if "$p" -c '' > /dev/null 2>&1; then py=$p; break; fi
    done
    if [ -z "$py" ] || ! "$py" -m unittest discover -s scripts -p 'test_*.py' >> "$log" 2>&1; then
      rm -f "$stamp"
      grep -E '^(ERROR|FAIL):' "$log" | head -30
      tail -5 "$log"
      echo "full-test.sh: not recorded, the Python tests in scripts/ did not pass. The whole output is in $log." >&2
      exit 1
    fi
  fi
  mv "$stamp" "$marker"
  tail -3 "$log"
  echo "full-test.sh: passed, and recorded from when it started."
  exit 0
fi

rm -f "$stamp"
grep ' \[E\]' "$log" | head -30
tail -5 "$log"
echo "full-test.sh: not recorded (flutter test exit $status). The whole output is in $log." >&2
exit 1
