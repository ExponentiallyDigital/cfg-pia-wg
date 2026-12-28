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

# Every digest here fails, and prints nothing, when one of its steps does, and record_fits refuses an empty one: with a
# sort that didn't work, no file was listed, every digest was the same one, and the record always fitted (ID-1288).

# $1 with a line ending, or nothing when it is empty.
ios_lines() { [ -z "$1" ] || printf '%s\n' "$1"; }

# Whether the record file $1 holds the digest $2, which must be one.
record_fits() { [ -n "$2" ] && [ "$(cat "$1" 2> /dev/null)" = "$2" ]; }

# The packages and the Flutter version the app is built with: the lockfile, and pubspec.yaml without its version line,
# which every build changes.
packages_lines() {
  p_text=$(sed '/^version:/d') || return 1
  p_text=$(printf '%s\n' "$p_text" | tr -d '\r') || return 1
  [ -n "$p_text" ] || return 1
  p_hash=$(printf '%s\n' "$p_text" | git hash-object --stdin) || return 1
  printf '%s pubspec.yaml\n' "$p_hash"
}

# One digest of every file under the given paths that git has or would add, as they are now.
ios_digest() {
  d_files=$(git ls-files -co --exclude-standard -- "$@") || return 1
  if [ -n "$d_files" ]; then
    d_files=$(printf '%s\n' "$d_files" | LC_ALL=C sort -u) || return 1
    [ -n "$d_files" ] || return 1
  fi
  d_hashes=$(printf '%s\n' "$d_files" | while IFS= read -r f; do
    [ -f "$f" ] || continue
    d_hash=$(git hash-object -- "$f") || exit 1
    printf '%s %s\n' "$d_hash" "$f"
  done) || return 1
  ios_lines "$d_hashes" | git hash-object --stdin
}

# What the iPhone tests cover: ios/ and the packages. The GitHub check that built the app for a Flutter or package update
# was removed (ID-1251), so an update makes this record stale too, a bot's that was merged on GitHub included.
ios_tests_digest() {
  t_files=$(ios_digest ios pubspec.lock) || return 1
  t_packages=
  if [ -f pubspec.yaml ]; then t_packages=$(packages_lines < pubspec.yaml) || return 1; fi
  { ios_lines "$t_files"; ios_lines "$t_packages"; } | git hash-object --stdin
}

# The same for a commit instead of the files here: $1 is the commit.
ios_tests_digest_at() {
  a_tree=$(git ls-tree -r "$1" -- ios pubspec.lock) || return 1
  if [ -n "$a_tree" ]; then
    a_tree=$(printf '%s\n' "$a_tree" | awk '{ h = $3; sub(/^[^\t]*\t/, ""); print $0 "\t" h }') || return 1
    a_tree=$(printf '%s\n' "$a_tree" | LC_ALL=C sort -t "$(printf '\t')" -k1,1) || return 1
    a_tree=$(printf '%s\n' "$a_tree" | awk -F '\t' '{ print $2 " " $1 }') || return 1
    [ -n "$a_tree" ] || return 1
  fi
  a_files=$(ios_lines "$a_tree" | git hash-object --stdin) || return 1
  a_packages=
  if git cat-file -e "$1:pubspec.yaml" 2> /dev/null; then
    a_packages=$(git show "$1:pubspec.yaml" | packages_lines) || return 1
  fi
  { ios_lines "$a_files"; ios_lines "$a_packages"; } | git hash-object --stdin
}

# What a Simulator run also covers: the app's screens and widgets.
ios_simulator_digest() { ios_digest ios lib/screens lib/widgets; }
