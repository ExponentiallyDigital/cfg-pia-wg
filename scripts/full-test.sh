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
