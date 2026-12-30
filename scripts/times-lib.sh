#!/bin/sh
# times-lib.sh - how long this PC's own scripts took, for the release email (ID-1340). Sourced, never run.
#
# One line for each run in .claude/script-times.tsv, which git ignores: when it began and ended, in seconds, what it was, and its
# result. scripts/release_report.py reads it. A fault here never stops the script that is being timed.

# Notes that $1 began at $2 (date +%s), has ended now, and how it ended: $3.
note_time() {
  times_root=$(git rev-parse --show-toplevel 2> /dev/null) || return 0
  { mkdir -p "$times_root/.claude" && printf '%s\t%s\t%s\t%s\n' "$2" "$(date +%s)" "$1" "$3" >> "$times_root/.claude/script-times.tsv"; } 2> /dev/null || return 0
}
