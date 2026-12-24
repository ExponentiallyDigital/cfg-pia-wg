#!/bin/sh
# ios-record-lib.sh - what an iPhone test run covered, shared by scripts/ios-tests.sh, which records it, and
# scripts/check-bash-rules.sh, which refuses a commit that changes ios/ without the record (ID-1106).
# The record is a digest of the files as they were when they were sent to the Mac, so any later change to one
# of them makes it stale. Sourced, never run.

IOS_TESTS_RECORD=.claude/ios-tests-passed
IOS_SIMULATOR_RECORD=.claude/ios-simulator-passed

# One digest of every file under the given paths that git has or would add, as they are now.
ios_digest() {
  git ls-files -co --exclude-standard -- "$@" | LC_ALL=C sort -u | while IFS= read -r f; do
    if [ -f "$f" ]; then printf '%s %s\n' "$(git hash-object -- "$f")" "$f"; fi
  done | git hash-object --stdin
}

# What the iPhone tests cover, and what a Simulator run also covers: the app's screens and widgets.
ios_tests_digest() { ios_digest ios; }
ios_simulator_digest() { ios_digest ios lib/screens lib/widgets; }
