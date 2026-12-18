#!/bin/sh
# check-process-read.sh - stops CHANGELOG.md and BACKLOG.md being edited without CHANGE-PROCESS.md (ID-876).
#
# Both files open with "Always read and follow CHANGE-PROCESS.md before changing this file", and CLAUDE.md says
# the same, yet ID-874 was written without it, at the top of its block instead of the bottom (2026-12-15).
#
# Called by a Claude Code PreToolUse hook on Edit, Write and MultiEdit (.claude/settings.json) as `pre`, with the
# tool call's JSON on stdin. It denies, with the reason, when the file is CHANGELOG.md or BACKLOG.md at the root
# of this repository and either:
#   1. CHANGE-PROCESS.md has not been read with the Read tool since the transcript's last compaction (a read
#      before a compaction is gone from Claude's context, so it does not count), or
#   2. the Edit puts a new item directly under the newest block's header, above the items already in it: the
#      items run oldest first, newest at the bottom (CHANGE-PROCESS.md sections 1 and 6).
#
# Output is the hook's JSON on stdout, or nothing. It always exits 0, and allows when jq, the transcript or the
# repository is missing, so a fault here never stops work. A read that covers only part of the file counts.
[ "$1" = "pre" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0

input=$(cat)
file=$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty' 2>/dev/null | tr '\\' '/')
[ -n "$file" ] || exit 0
root=$(git rev-parse --show-toplevel 2>/dev/null | tr '\\' '/')
[ -n "$root" ] || exit 0

# Windows hands over the drive letter in either case, so compare lower-cased and cut by length.
lower_file=$(printf '%s' "$file" | tr 'A-Z' 'a-z')
lower_root=$(printf '%s' "$root" | tr 'A-Z' 'a-z')
case "$lower_file" in
  "$lower_root"/*) rel=$(printf '%s' "$file" | cut -c$((${#root} + 2))-) ;;
  *) exit 0 ;; # not in this repository
esac
case "$rel" in
  CHANGELOG.md | BACKLOG.md) ;;
  *) exit 0 ;;
esac

deny() {
  jq -nc --arg reason "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
  exit 0
}

# 1. Read since the last compaction. input_line_number is the transcript line of each compact_boundary record.
transcript=$(printf '%s' "$input" | jq -r '.transcript_path // empty' 2>/dev/null | tr '\\' '/')
if [ -n "$transcript" ] && [ -f "$transcript" ]; then
  start=$(jq -rR 'fromjson? | select(.type == "system" and .subtype == "compact_boundary") | input_line_number' "$transcript" 2>/dev/null | tail -1)
  [ -n "$start" ] || start=1
  if ! tail -n +"$start" "$transcript" |
    jq -rR 'fromjson? | select(.type == "assistant") | .message.content[]? | select(.type == "tool_use" and .name == "Read") | .input.file_path // empty' 2>/dev/null |
    tr '\\' '/' | tr 'A-Z' 'a-z' | grep -q '/change-process\.md$'; then
    deny "$rel opens with: Always read and follow CHANGE-PROCESS.md before changing this file. It has not been read in this conversation since its last compaction. Read CHANGE-PROCESS.md in full with the Read tool, check the change against every rule in it (new items go at the bottom of the current block, only Known, DoD, Plan, Now, Closed and Partly done lines), then repeat the edit. (Andrew, 2026-12-15, ID-876)"
  fi
fi

# 2. A new item directly under the newest block's header.
if [ "$rel" = "CHANGELOG.md" ] && [ -f "$root/$rel" ]; then
  # The edit's old text ends at an "in progress" header, and its new text is that text plus a new item.
  under=$(printf '%s' "$input" | jq -r '(.tool_input.old_string // "") as $o | (.tool_input.new_string // "") as $n | if ($o | test(" - in progress\\n*$")) and ($n | startswith($o)) and ($n[($o | length):] | test("^\\n*- ID-")) then "yes" else "no" end' 2>/dev/null)
  if [ "$under" = "yes" ]; then
    # Only when the block already has items: the first item of an empty block is at the bottom as well as the top.
    first=$(awk '/^20[0-9][0-9]-[0-9][0-9]-[0-9][0-9] v[0-9.]+ build [0-9]+ - /{f=1; next} f && NF {print; exit}' "$root/$rel")
    case "$first" in
      '- ID-'*) deny "CHANGE-PROCESS.md sections 1 and 6: the items in a release block run oldest first, so a new item goes at the bottom of the current block, after the last item, never directly under the header. (Andrew, 2026-12-15, ID-876)" ;;
      *) ;;
    esac
  fi
fi
exit 0
