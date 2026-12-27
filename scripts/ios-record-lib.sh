#!/bin/sh
# ios-record-lib.sh - what an iPhone test run covered, shared by scripts/ios-tests.sh, which records it, and
# scripts/check-bash-rules.sh, which refuses a commit that changes them without the record (ID-1106), and
# scripts/release-preflight.sh, which refuses a release without it (ID-1251).
# The record is a digest of the files as they were when they were sent to the Mac, so any later change to one
# of them makes it stale. Sourced, never run.

# shellcheck disable=SC2034 # for the scripts that source this file
IOS_TESTS_RECORD=.claude/ios-tests-passed
# shellcheck disable=SC2034 # for the scripts that source this file
IOS_SIMULATOR_RECORD=.claude/ios-simulator-passed

# The packages and the Flutter version the app is built with: the lockfile, and pubspec.yaml without its version line,
# which every build changes.
packages_lines() {
  printf '%s pubspec.yaml\n' "$(sed '/^version:/d' | tr -d '\r' | git hash-object --stdin)"
}

# One digest of every file under the given paths that git has or would add, as they are now.
ios_digest() {
  git ls-files -co --exclude-standard -- "$@" | LC_ALL=C sort -u | while IFS= read -r f; do
    if [ -f "$f" ]; then printf '%s %s\n' "$(git hash-object -- "$f")" "$f"; fi
  done | git hash-object --stdin
}

# What the iPhone tests cover: ios/ and the packages. The GitHub check that built the app for a Flutter or package update
# was removed (ID-1251), so an update makes this record stale too, a bot's that was merged on GitHub included.
ios_tests_digest() {
  {
    ios_digest ios pubspec.lock
    if [ -f pubspec.yaml ]; then packages_lines < pubspec.yaml; fi
  } | git hash-object --stdin
}

# The same for a commit instead of the files here: $1 is the commit.
ios_tests_digest_at() {
  {
    git ls-tree -r "$1" -- ios pubspec.lock | awk '{ h = $3; sub(/^[^\t]*\t/, ""); print $0 "\t" h }' | LC_ALL=C sort -t "$(printf '\t')" -k1,1 |
      awk -F '\t' '{ print $2 " " $1 }' | git hash-object --stdin
    if git cat-file -e "$1:pubspec.yaml" 2> /dev/null; then git show "$1:pubspec.yaml" | packages_lines; fi
  } | git hash-object --stdin
}

# What a Simulator run also covers: the app's screens and widgets.
ios_simulator_digest() { ios_digest ios lib/screens lib/widgets; }
