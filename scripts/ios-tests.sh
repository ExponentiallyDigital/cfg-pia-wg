#!/bin/sh
# ios-tests.sh - the iPhone tests on the MacBook, recorded so a commit that changes ios/ or the packages can be
# made, and a release go out (ID-1106, ID-1251). GitHub runs none of this: its simulator check was removed.
#
#   sh scripts/ios-tests.sh                the iPhone tests (ios/RunnerTests)
#   sh scripts/ios-tests.sh --simulator    and the app built signed, installed and launched on a Simulator, which
#                                          a change to a screen or a widget needs
#
# The tree as it is now, committed or not, is copied to ~/cfg-ios-test on the Mac, run there by
# scripts/ios-tests-mac.sh and removed. The Mac's own clone is not touched. `ssh macbook` must work.
sim=""
case "${1:-}" in
  '') ;;
  --simulator) sim=simulator ;;
  *)
    echo "usage: sh scripts/ios-tests.sh [--simulator]" >&2
    exit 2
    ;;
esac

root=$(git rev-parse --show-toplevel 2> /dev/null) || exit 2
lib=$(cd "$(dirname "$0")" && pwd)/ios-record-lib.sh
cd "$root" || exit 2
# shellcheck source=scripts/ios-record-lib.sh
. "$lib"
# shellcheck source=scripts/times-lib.sh
. "${lib%/*}/times-lib.sh"
ios_began=$(date +%s)
mkdir -p .claude/testing/logs
log=.claude/testing/logs/ios-tests.log

# Taken before the copy, so a file changed while the Mac is working makes the record stale.
# Before anything is run or removed: a record of nothing would fit any files (ID-1288).
tests=$(ios_tests_digest) && [ -n "$tests" ] && simulator=$(ios_simulator_digest) && [ -n "$simulator" ] || {
  echo "git or sort failed, so what this run covers can't be recorded. Nothing was run." >&2
  exit 1
}
rm -f "$IOS_TESTS_RECORD"
[ -z "$sim" ] || rm -f "$IOS_SIMULATOR_RECORD"

if ! git ls-files -co --exclude-standard | while IFS= read -r f; do
  if [ -f "$f" ]; then printf '%s\n' "$f"; fi
done | tar -czf - -T - | ssh macbook 'rm -rf ~/cfg-ios-test && mkdir -p ~/cfg-ios-test && tar -xzf - -C ~/cfg-ios-test'; then
  echo "ios-tests.sh: the tree could not be copied to the Mac." >&2
  exit 1
fi

# zsh -l for the Mac's own PATH; the run reads nothing from this end, since some tools there consume stdin.
ssh macbook "zsh -l ~/cfg-ios-test/scripts/ios-tests-mac.sh $sim < /dev/null" > "$log" 2>&1
status=$?
tail -12 "$log"

if [ "$status" -ne 0 ] || ! grep -q '^IOS-TESTS-PASSED' "$log"; then
  echo "ios-tests.sh: not recorded (exit $status). The whole output is in $log." >&2
  exit 1
fi
printf '%s\n' "$tests" > "$IOS_TESTS_RECORD"
if [ -n "$sim" ]; then
  if ! grep -q '^IOS-SIMULATOR-PASSED' "$log"; then
    echo "ios-tests.sh: the tests are recorded, the Simulator run is not. The whole output is in $log." >&2
    exit 1
  fi
  printf '%s\n' "$simulator" > "$IOS_SIMULATOR_RECORD"
fi
note_time "iPhone tests" "$ios_began" passed
echo "ios-tests.sh: passed and recorded."
