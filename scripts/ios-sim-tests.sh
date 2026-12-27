#!/bin/sh
# ios-sim-tests.sh - the iPhone tests (ios/RunnerTests) on a simulator that is known to be running, with one second try when
# it stalls (ID-1204). On the MacBook, from scripts/ios-tests-mac.sh. Until ID-1251 a GitHub check ran it too.
#
#   sh scripts/ios-sim-tests.sh SIMULATOR_ID
#
# From 18 to 26 December 2026 the test step ran 28 times on GitHub, and 4 of those hit its 20-minute limit with no test
# started. The simulator was shut down when xcodebuild began, and xcodebuild gave up connecting to it after 120 seconds; so
# did a run that then passed. So this:
#   1. builds the tests first, which needs no simulator and is not part of any limit below;
#   2. boots the simulator and waits until it says it has finished booting;
#   3. runs the tests, and calls it a stall when none has started after START_LIMIT seconds;
#   4. on a stall, in the boot or the tests: ends xcodebuild, keeps the simulator's own logs in ios-sim-logs/, shuts the
#      simulator down and does 2 and 3 once more. A second stall fails.
# A test that fails is a failure and is never tried again. xcodebuild's output is in xcodebuild-test.log.
#
# Seconds, which a test shortens: BOOT_LIMIT 240, START_LIMIT 240, RUN_LIMIT 300 (all four tests, once started), POLL 5.
set -u
udid="${1:-}"
[ -n "$udid" ] || { echo "usage: sh scripts/ios-sim-tests.sh SIMULATOR_ID" >&2; exit 2; }
BOOT_LIMIT="${BOOT_LIMIT:-240}"
START_LIMIT="${START_LIMIT:-240}"
RUN_LIMIT="${RUN_LIMIT:-300}"
POLL="${POLL:-5}"
log=xcodebuild-test.log
kept=ios-sim-logs
started="[Tt]est [Cc]ase .*started|[Tt]est [Cc]ase .*(passed|failed)|Test Suite 'All tests' started"
: >"$log"

say() { printf '%s %s\n' "$(date -u +%H:%M:%S)" "$*"; }

# Ends process $1 and what it started, by force when asking doesn't work.
end_process() {
  pkill -TERM -P "$1" 2>/dev/null
  kill -TERM "$1" 2>/dev/null
  n=0
  while kill -0 "$1" 2>/dev/null && [ "$n" -lt 10 ]; do
    sleep 1
    n=$((n + 1))
  done
  pkill -KILL -P "$1" 2>/dev/null
  kill -KILL "$1" 2>/dev/null
  wait "$1" 2>/dev/null
}

# Runs the rest of its arguments for at most $1 seconds. Its own exit code, or 124 when the time ran out. macOS has had no
# `timeout`, and a hung simulator holds the command that asks it something.
within() {
  limit=$1
  shift
  "$@" &
  w_pid=$!
  w_start=$(date +%s)
  while kill -0 "$w_pid" 2>/dev/null; do
    if [ $(($(date +%s) - w_start)) -ge "$limit" ]; then
      end_process "$w_pid"
      return 124
    fi
    sleep 1
  done
  wait "$w_pid"
}

xcode() {
  xcodebuild "$1" -workspace ios/Runner.xcworkspace -scheme Runner -destination "id=$udid" \
    -only-testing:RunnerTests -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO
}

boot() {
  say "booting the simulator"
  within "$BOOT_LIMIT" xcrun simctl bootstatus "$udid" -b >ios-boot.log 2>&1
  b_code=$?
  tail -n 3 ios-boot.log
  rm -f ios-boot.log
  if [ "$b_code" -ne 0 ]; then
    say "STALL: the simulator had not finished booting (exit $b_code, limit $BOOT_LIMIT seconds)"
    return 1
  fi
  say "the simulator has finished booting"
}

# Runs the tests. 0 when they passed, 1 when they failed, 2 when none started in time or they never ended.
run_tests() {
  say "starting the tests"
  before=$(wc -l <"$log")
  xcode test-without-building >>"$log" 2>&1 &
  t_pid=$!
  t_start=$(date +%s)
  first=
  while kill -0 "$t_pid" 2>/dev/null; do
    sleep "$POLL"
    now=$(($(date +%s) - t_start))
    if [ -z "$first" ] && tail -n +"$((before + 1))" "$log" | grep -Eq "$started"; then
      first=$now
      say "the first test started within $now seconds"
    fi
    if [ -z "$first" ] && [ "$now" -ge "$START_LIMIT" ] && kill -0 "$t_pid" 2>/dev/null; then
      say "STALL: no test had started after $now seconds"
      end_process "$t_pid"
      return 2
    fi
    if [ -n "$first" ] && [ $((now - first)) -ge "$RUN_LIMIT" ]; then
      say "STALL: the tests had not ended $RUN_LIMIT seconds after the first one started"
      end_process "$t_pid"
      return 2
    fi
  done
  if wait "$t_pid"; then return 0; fi
  return 1
}

# What there is to explain stall number $1 with. Each command has a limit, since the simulator may answer nothing.
keep_logs() {
  mkdir -p "$kept"
  within 30 xcrun simctl list devices >"$kept/stall-$1-devices.txt" 2>&1
  tail -n 5000 "$HOME/Library/Logs/CoreSimulator/CoreSimulator.log" >"$kept/stall-$1-CoreSimulator.log" 2>/dev/null
  within 60 xcrun simctl spawn "$udid" log show --last 15m --style compact >"$kept/stall-$1-simulator.log" 2>&1
  ps axo pid,etime,pcpu,command | sort -k3 -rn | head -n 40 >"$kept/stall-$1-processes.txt" 2>/dev/null
  say "the simulator's logs are in $kept/"
}

if ! xcode build-for-testing >>"$log" 2>&1; then
  say "FAILED: the tests did not build"
  tail -n 40 "$log"
  exit 1
fi
say "the tests are built"

try=1
while :; do
  if boot; then
    run_tests
    result=$?
  else
    result=2
  fi
  [ "$result" -eq 2 ] || break
  keep_logs "$try"
  within 60 xcrun simctl shutdown "$udid" >/dev/null 2>&1
  if [ "$try" -ge 2 ]; then
    say "FAILED: the simulator stalled twice. No fault in the app is shown by this; read $kept/ and $log"
    exit 1
  fi
  try=2
  say "trying once more"
done

grep -iE "test case|error:|executed|\*\* test" "$log"
if [ "$result" -ne 0 ]; then
  say "FAILED: xcodebuild test"
  exit 1
fi
# A run that compiled no tests also "succeeds", so count them. Newer Xcode says "Test case", older "Test Case".
passed=$(grep -ciE "test case .*passed" "$log")
if [ "$passed" -lt 4 ]; then
  say "FAILED: expected 4 iPhone tests to pass (ios/RunnerTests), saw $passed"
  exit 1
fi
[ "$try" -eq 1 ] || say "passed on the second try, after a stall"
echo "Tests passed: $passed"
