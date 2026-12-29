#!/bin/sh
# check-docs-read.sh - stops work in this repository starting from a summary instead of the documents (ID-912).
#
# CLAUDE.md says to read .claude/CONTEXT.md section 1 and CHANGE-PROCESS.md before starting work. After a compaction
# Claude carries on from a summary, which keeps what the work was and drops what the rules say, and on 2026-12-19 that
# is how documented rules were broken one after another (items committed with only a Now: line, no review offered).
# Section 1.1 of CONTEXT.md says a rule broken again moves up a rung, to a check.
#
# Called by a Claude Code PreToolUse hook on Edit, Write, MultiEdit and Bash (.claude/settings.json) as `pre`, with the
# tool call's JSON on stdin. It denies, with the reason, when:
#   1. an Edit, Write or MultiEdit names a file inside this repository, or a Bash command runs `git commit` or
#      `git push`, and .claude/CONTEXT.md has not been read, from its first line to the end of section 1, since the
#      transcript's last compaction (one read or several that join up), or
#   2. a Bash command runs `git commit` and CHANGE-PROCESS.md has not been read since then either.
# A read before a compaction is gone from Claude's context, so it does not count. check-process-read.sh still asks for
# CHANGE-PROCESS.md before CHANGELOG.md or BACKLOG.md is edited.
#
# Output is the hook's JSON on stdout, or nothing. It always exits 0, and allows when jq, the transcript or the
# repository is missing, so a fault here never stops work.
[ "$1" = "pre" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0

# shellcheck disable=SC1091 # command-lib.sh, checked as a file of its own
. "$(cd "$(dirname "$0")" && pwd)/command-lib.sh"
input=$(cat)
root=$(git rev-parse --show-toplevel 2>/dev/null | tr '\\' '/' | tr -d '\r')
[ -n "$root" ] || exit 0

tool=$(printf '%s' "$input" | jq -r '.tool_name // empty' 2>/dev/null | tr -d '\r')
need_process=no
case "$tool" in
  Bash)
    cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null | commands_run)
    case "$cmd" in
      *'git commit'*) need_process=yes ;;
      *'git push'*) ;;
      *) exit 0 ;;
    esac
    ;;
  *)
    file=$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty' 2>/dev/null | tr '\\' '/' | tr -d '\r')
    [ -n "$file" ] || exit 0
    # Windows hands over the drive letter in either case, so compare lower-cased.
    lower_file=$(printf '%s' "$file" | tr 'A-Z' 'a-z')
    lower_root=$(printf '%s' "$root" | tr 'A-Z' 'a-z')
    case "$lower_file" in
      "$lower_root"/*) ;;
      *) exit 0 ;; # not in this repository
    esac
    ;;
esac

transcript=$(printf '%s' "$input" | jq -r '.transcript_path // empty' 2>/dev/null | tr '\\' '/' | tr -d '\r')
[ -n "$transcript" ] && [ -f "$transcript" ] || exit 0

deny() {
  reason=$1
  jq -nc --arg reason "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
  exit 0
}

# The transcript from the last compaction on. input_line_number is the line of each compact_boundary record.
start=$(jq -rR 'fromjson? | select(.type == "system" and .subtype == "compact_boundary") | input_line_number' "$transcript" 2>/dev/null | tail -1)
[ -n "$start" ] || start=1
reads=$(mktemp)
trap 'rm -f "$reads"' EXIT
# One line per Read call: the path, lower-cased with forward slashes, then its first line and its line count.
tail -n +"$start" "$transcript" |
  jq -rR 'fromjson? | select(.type == "assistant") | .message.content[]? | select(.type == "tool_use" and .name == "Read")
    | "\((.input.file_path // "") | gsub("\\\\"; "/") | ascii_downcase) \((.input.offset // 1) | if . < 1 then 1 else . end) \(.input.limit // 100000)"' 2>/dev/null >"$reads"

# Section 1 ends on the line before the "Conventions in force" heading.
context="$root/.claude/CONTEXT.md"
[ -f "$context" ] || exit 0
end=$(grep -n '^### Conventions in force' "$context" | head -1 | cut -d: -f1)
end=$((${end:-121} - 1))

# The reads of CONTEXT.md that join up from its first lines: the last line they reach.
# No `sort`: Windows has its own, and it shadows the Unix one on some paths. awk repeats until no read adds a line.
reached=$(grep '/\.claude/context\.md ' "$reads" |
  awk '{ s[NR] = $2; e[NR] = $2 + $3 - 1 } END { c = 5; do { moved = 0; for (i = 1; i <= NR; i++) if (s[i] <= c + 1 && e[i] > c) { c = e[i]; moved = 1 } } while (moved); print c }')
if [ "${reached:-5}" -lt "$end" ]; then
  deny ".claude/CONTEXT.md section 1 (lines 1 to $end) has not been read in this conversation since its last compaction; the farthest read reaches line ${reached:-0}. CLAUDE.md says to read it before starting work, and a summary carries what the work was, not what the rules say. Read it with the Read tool, check the work against every rule in it, then repeat the call. (Andrew, 2026-12-19, ID-912)"
fi
if [ "$need_process" = yes ] && ! grep -q '/change-process\.md ' "$reads"; then
  deny "CHANGE-PROCESS.md has not been read in this conversation since its last compaction, and a commit follows its section 8 steps. Read it in full with the Read tool, then repeat the commit. (Andrew, 2026-12-19, ID-912)"
fi
exit 0
