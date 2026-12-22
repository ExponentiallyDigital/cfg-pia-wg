#!/bin/sh
# check-house-style-read.sh - a screen is not edited until the house style has been read (ID-1003).
#
# CLAUDE.md says to read ARCHITECTURE.md section 13 before any screen, widget, colour or text change. It was skipped
# after build 602 and again on 2026-12-21, when the file was too large to read whole and work went on without it.
# Section 1.1 of CONTEXT.md says a rule broken again moves up a rung, to a check.
#
# Called by a Claude Code PreToolUse hook on Edit, Write and MultiEdit (.claude/settings.json) as `pre`, with the tool
# call's JSON on stdin. It denies, with the reason, an edit of lib/screens/, lib/widgets/, lib/watchdog_dialog.dart,
# lib/app_colors.dart or lib/app_shell.dart until section 13 has been read since the transcript's last compaction (one
# read or several that join up).
#
# Output is the hook's JSON on stdout, or nothing. It always exits 0, and allows when jq, the transcript, the file or
# the section is missing, so a fault here never stops work.
[ "$1" = "pre" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0

input=$(cat)
root=$(git rev-parse --show-toplevel 2>/dev/null | tr '\\' '/' | tr -d '\r')
[ -n "$root" ] || exit 0
file=$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty' 2>/dev/null | tr '\\' '/' | tr -d '\r')
[ -n "$file" ] || exit 0
# Windows hands over the drive letter in either case, so compare lower-cased.
lower_file=$(printf '%s' "$file" | tr 'A-Z' 'a-z')
lower_root=$(printf '%s' "$root" | tr 'A-Z' 'a-z')
case "$lower_file" in
  "$lower_root"/lib/screens/* | "$lower_root"/lib/widgets/* | "$lower_root"/lib/watchdog_dialog.dart) ;;
  "$lower_root"/lib/app_colors.dart | "$lower_root"/lib/app_shell.dart) ;;
  *) exit 0 ;;
esac

transcript=$(printf '%s' "$input" | jq -r '.transcript_path // empty' 2>/dev/null | tr '\\' '/' | tr -d '\r')
[ -n "$transcript" ] && [ -f "$transcript" ] || exit 0
doc="$root/ARCHITECTURE.md"
[ -f "$doc" ] || exit 0
first=$(grep -n '^## 13\. ' "$doc" | head -1 | cut -d: -f1)
[ -n "$first" ] || exit 0
# The section ends on the line before the next one, or at the end of the file.
next=$(awk -v s="$first" 'NR > s && /^## / { print NR; exit }' "$doc")
if [ -n "$next" ]; then last=$((next - 1)); else last=$(awk 'END { print NR }' "$doc"); fi

start=$(jq -rR 'fromjson? | select(.type == "system" and .subtype == "compact_boundary") | input_line_number' "$transcript" 2>/dev/null | tail -1)
[ -n "$start" ] || start=1
# The farthest line the reads of ARCHITECTURE.md reach, joined up from the section's first line.
reached=$(tail -n +"$start" "$transcript" |
  jq -rR 'fromjson? | select(.type == "assistant") | .message.content[]? | select(.type == "tool_use" and .name == "Read")
    | "\((.input.file_path // "") | gsub("\\\\"; "/") | ascii_downcase) \((.input.offset // 1) | if . < 1 then 1 else . end) \(.input.limit // 100000)"' 2>/dev/null |
  grep '/architecture\.md ' |
  awk -v from="$first" '{ s[NR] = $2; e[NR] = $2 + $3 - 1 } END { c = from - 1; do { moved = 0; for (i = 1; i <= NR; i++) if (s[i] <= c + 1 && e[i] > c) { c = e[i]; moved = 1 } } while (moved); print c }')
[ "${reached:-0}" -ge "$last" ] && exit 0

reason="ARCHITECTURE.md section 13, House style, (lines $first to $last) has not been read in this conversation since its last compaction. CLAUDE.md says to read it, with the HOUSE STYLE bullets of .claude/CONTEXT.md section 4.1, before any screen, widget, colour or text change. Read those lines with the Read tool, list the rules that apply, then repeat the call. (Andrew, 2026-12-21, ID-1003)"
jq -nc --arg reason "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
exit 0
