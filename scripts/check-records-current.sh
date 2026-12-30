#!/bin/sh
# check-records-current.sh - a turn doesn't end with a correction captured nowhere, or a work item left behind
# (ID-1226, ID-1223).
#
# A Claude Code Stop hook (.claude/settings.json), with the hook's JSON on stdin. It blocks the stop once, saying what to
# do, for any of these:
#
#   1. a line of .claude/testing/failures.log in the form `CORRECTION: <what> -> <where captured>` that names no place it
#      was captured: a work item ID, a rule's document, a script or a memory note. On 2026-12-26 four corrections were
#      acted on or only logged, and Andrew found them by asking;
#   2. the message that began the turn is worded as a correction, and no CORRECTION line has been logged since it;
#   3. the turn committed, pushed, merged or ran a store workflow, or began with Andrew's answer to a question, and
#      BACKLOG.md has not changed since the turn began. It lists the release plan's steps with their statuses (ID-1356) and
#      the open items' Now: lines, to be read against what just happened. Twice on 2026-12-26 they had fallen behind. It can't tell whether a line is wrong, only show it.
#
# It lets the stop through when it has already blocked this turn (stop_hook_active). It always exits 0, and says nothing
# when jq, the transcript or the repository is missing, so a fault here never stops work.
input=$(cat)
command -v jq >/dev/null 2>&1 || exit 0
[ "$(printf '%s' "$input" | jq -r '.stop_hook_active // false' 2>/dev/null | tr -d '\r')" = "true" ] && exit 0
lib=$(cd "$(dirname "$0")" && pwd)/correction-words.sh
root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
cd "$root" || exit 0
# shellcheck disable=SC1090 # correction-words.sh, checked as a file of its own
[ -f "$lib" ] && . "$lib" || exit 0
# shellcheck disable=SC1090 # command-lib.sh, checked as a file of its own
. "${lib%/*}/command-lib.sh"

block() {
  reason="$1"
  jq -nc --arg reason "$reason" '{decision: "block", reason: $reason}'
  exit 0
}

log=.claude/testing/failures.log
captured='ID-[0-9]+|[A-Za-z0-9_-]+[.](md|sh|py|dart|json)|CONTEXT|CLAUDE|memory'

if [ -f "$log" ]; then
  loose=$(grep '| by hand | CORRECTION:' "$log" |
    awk -v ok="$captured" '{ n = index($0, " -> "); if (!n || substr($0, n + 4) !~ ok) print }' | cut -c1-300)
  [ -z "$loose" ] || block "ID-1226: these corrections of Andrew's name no place they were captured. Capture each (a rule, a work item or a hook), then end its line in $log with ' -> ' and that place:
$loose"
fi

transcript=$(printf '%s' "$input" | jq -r '.transcript_path // empty' 2>/dev/null | tr '\\' '/' | tr -d '\r')
[ -f "$transcript" ] || exit 0
turn=$(turn_line "$transcript")
[ -n "$turn" ] || exit 0
# When the turn began, in seconds; without it neither of the other two can be judged.
began=$(sed -n "${turn}p" "$transcript" | jq -r '.timestamp // empty | sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601' 2>/dev/null | tr -d '\r')
case "$began" in '' | *[!0-9]*) exit 0 ;; *) ;; esac

if sent_words_on "$transcript" "$turn" | is_correction; then
  # The log's own times are UTC and sort as text.
  since=$(jq -nr --argjson t "$began" '$t | todateiso8601' | tr -d '\r')
  [ -f "$log" ] && logged=$(grep '| by hand | CORRECTION:' "$log" | awk -v s="$since" '$1 >= s' | head -1)
  [ -n "$logged" ] || block "ID-1226: Andrew's message reads as a correction, and none has been logged since it. Capture it, then: sh scripts/log-failure.sh add \"CORRECTION: <what> -> <the rule, item or hook that has it>\". If it was not a correction, say so in the reply instead."
fi

[ -f BACKLOG.md ] || exit 0
changed=$(stat -c %Y BACKLOG.md 2>/dev/null) || exit 0
[ "$changed" -lt "$began" ] || exit 0

why=""
if tail -n +"$turn" "$transcript" |
  jq -rR 'fromjson? | select(.type == "assistant") | .message.content[]? | select(.type == "tool_use") | .input.command? // empty | . + "\u001e"' 2>/dev/null | commands_run |
  grep -Eq '(^|[;&|[:space:]])(git[[:space:]]+(commit|push)|gh[[:space:]]+(pr[[:space:]]+(merge|close)|workflow[[:space:]]+run)|sh[[:space:]]+scripts/drive-release\.sh)([[:space:]]|$)'; then
  why="this turn committed, pushed or ran a release step"
else
  # An answer: the last thing Claude said before the turn ended in a question.
  asked=$(head -n $((turn - 1)) "$transcript" |
    jq -rR 'fromjson? | select(.type == "assistant") | [.message.content[]? | select(.type == "text") | .text] | select(length > 0) | join(" ") | gsub("\\s+$"; "") | .[-1:]' 2>/dev/null |
    tail -1 | tr -d '\r')
  # A notification from the harness is not Andrew answering.
  if [ "$asked" = "?" ] && sent_words_on "$transcript" "$turn" | grep -Evq '^[[:space:]]*(<task-notification>|\[SYSTEM NOTIFICATION|$)'; then
    why="this turn began with Andrew's answer to a question"
  fi
fi
[ -n "$why" ] || exit 0

open=$(awk '{ sub(/\r$/, "") }
  /^## / { p = /^## [0-9]+\. (Current Release|Blocked)/ }
  p && /^[0-9]+\. / { step = length($0) > 90 ? substr($0, 1, 90) "..." : $0 }
  p && step != "" && /^   - (To do|WIP|Waiting|Done|Dropped)$/ { print "Plan, step " step " [" substr($0, 6) "]"; step = "" }
  p && /^   - ([A-Z]\.|Need,) .* Answer: open$/ { print "Plan, still open: " substr($0, 6, 90) "..." }
  p && /^- ID-/ { id = $2 }
  p && /^  - Now: / { print id ": " substr($0, 10) }' BACKLOG.md)
[ -n "$open" ] || exit 0
block "ID-1223: $why, and BACKLOG.md has not changed since it began. Read each step of the release plan and each open line against what just happened; update what is out of date (a step's status in BACKLOG.md, an item with python scripts/work_item.py now ID-N \"...\"), and add an item for anything newly left to do. If all are right, say so in one line.
$open"
