#!/bin/sh
# log-failure.sh - every failure and change of approach lands in one file, for the session review to read (ID-1162).
#
# CONTEXT.md section 1.1 has required capture since ID-1108 and it rested on Claude remembering. On 2026-12-26 seven
# failures in one session were worked around and none was recorded.
#
#   log-failure.sh stop                 Claude Code Stop hook (.claude/settings.json), with the hook's JSON on stdin.
#                                       Reads what the session's transcript gained since the last run and logs every
#                                       tool call that came back as an error, but for a search that found nothing.
#   log-failure.sh add "what and why"   By hand, for what raises no error: an approach dropped, a check that passed
#                                       and was wrong, a failure hidden by a pipe.
#
# The transcript and not the PostToolUseFailure hook: probed on 2026-12-26 with Claude Code 2.1.356, that hook fired for
# a failed Bash and a failed PowerShell command, and not for a call a PreToolUse hook denied or an Edit whose text was
# not found. The transcript had all four, each a "user" entry holding a tool_result with is_error true.
#
# The log is .claude/testing/failures.log, which git ignores: commands carry names and addresses. What looks like a
# credential is removed before it is written. It exits 0 whatever happens, so a fault here never stops work.
root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
dir="$root/.claude/testing"
log="$dir/failures.log"

case "$1" in
  add)
    [ -n "$2" ] || { echo "usage: log-failure.sh add \"what failed or changed, and why\"" >&2; exit 2; }
    mkdir -p "$dir"
    printf '%s | by hand | %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$2" >>"$log"
    tail -n 1 "$log"
    exit 0
    ;;
  stop) ;;
  *) exit 0 ;;
esac

command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)
transcript=$(printf '%s' "$input" | jq -r '.transcript_path // empty' 2>/dev/null | tr -d '\r' | tr '\\' '/')
session=$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null | tr -cd 'A-Za-z0-9-')
[ -n "$session" ] && [ -f "$transcript" ] || exit 0
mkdir -p "$dir"
state="$dir/failures-$session.offset"
from=$(cat "$state" 2>/dev/null)
case "$from" in '' | *[!0-9]*) from=0 ;; *) ;; esac

chunk=$(mktemp) || exit 0
trap 'rm -f "$chunk" "$chunk.whole"' EXIT
tail -c "+$((from + 1))" "$transcript" >"$chunk"
# A last line still being written waits for the next run.
if [ -s "$chunk" ] && [ "$(tail -c 1 "$chunk" | wc -l)" -eq 0 ]; then
  sed '$d' "$chunk" >"$chunk.whole"
  mv "$chunk.whole" "$chunk"
fi
[ -s "$chunk" ] || exit 0
to=$((from + $(wc -c <"$chunk")))

grep -E '"type":"tool_use"|"is_error":true' "$chunk" | jq -Rrn '
  def redact:
    gsub("(?i)bearer\\s+[^\\s\"\u0027]+"; "bearer [redacted]")
    | gsub("(?<k>(?i)(token|password|passwd|passphrase|secret|api[_-]?key|authorization)[\"\u0027]?\\s*[=:]\\s*[\"\u0027]?)[^\\s\"\u0027]{4,}"; "\(.k)[redacted]")
    | gsub("gh[pousr]_[A-Za-z0-9]{10,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9_-]{16,}|(goog|appl|strp)_[A-Za-z0-9]{10,}|AIza[A-Za-z0-9_-]{20,}|eyJ[A-Za-z0-9_.-]{20,}|[A-Za-z0-9+]{40,}={0,2}"; "[redacted]");
  # Whole, however long: the cause is often at the end (ID-1182).
  def line: redact | gsub("[\\s|]+"; " ");
  def text: if type == "string" then . else [.[]? | .text? // empty] | join(" ") end;
  # A search that found nothing is an answer, not a failure (ID-1253). grep ends with 1 for that and with 2 for an error, and a
  # command ends as its last statement does. So: exit code 1, and the last statement is one pipeline ending in grep, reached
  # whatever came before. Quoted text is taken out first, since it can hold any of these signs. A doubtful one is logged.
  def found_nothing($command; $said):
    ($said | test("^Exit code 1(\\s|$)"))
    and ($command
      | gsub("\\\\\n"; " ") | gsub("\u0027[^\u0027]*\u0027"; "Q") | gsub("\"(\\\\.|[^\"\\\\])*\""; "Q")
      | (test("(^|[\\s;])set -[a-z]*e|pipefail") | not)
        and ([splits("[;\n]")] | map(select(test("\\S"))) | last // ""
          | sub("^\\s*cd\\s+\\S+\\s*&&"; "")
          | (test("&&|\\|\\||[()`{}]|\\$\\(") | not)
            and ([splits("\\|")] | last | test("^\\s*(git\\s+grep|[ef]?grep|rg)\\s"))));
  reduce (inputs | fromjson?) as $m ({calls: {}, out: []};
    reduce ($m.message.content? | if type == "array" then .[] else empty end) as $b (.;
      if $b.type == "tool_use" then
        .calls[$b.id] = {name: $b.name, what: ($b.input.command // $b.input.file_path // ($b.input | tostring))}
      elif $m.type == "user" and $b.type == "tool_result" and $b.is_error == true
        and (found_nothing(.calls[$b.tool_use_id].what // ""; $b.content | text) | not) then
        .out += [[($m.timestamp // ""), (.calls[$b.tool_use_id].name // "?"),
                  (.calls[$b.tool_use_id].what // "" | line), ($b.content | text | line)] | join(" | ")]
      else . end))
  | .out[]' 2>/dev/null | tr -d '\r' >>"$log"

printf '%s\n' "$to" >"$state"
exit 0
