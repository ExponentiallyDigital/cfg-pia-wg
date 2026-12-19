#!/bin/sh
# check-review-offered.sh - a correction from Andrew is followed by the offer of a review (ID-913).
#
# Rule (CONTEXT.md section 1.1, CHANGE-PROCESS.md section 8 step 7): a session that had a correction ends with one line
# offering a review of what went wrong and how to stop it recurring. It was a sentence, and it was skipped through
# 2026-11-22 until Andrew noticed, and again on 2026-12-19.
#
# A Claude Code Stop hook (.claude/settings.json). It reads the hook's JSON on stdin, which names the session transcript,
# and blocks the stop once when the user message that began this turn has correction wording ("unacceptable", "you
# should have", "again and again" and the like) and no reply since it mentions a review. It lets the stop through when
# there is no such wording, when the reply mentions a review, and when it has already blocked this turn
# (stop_hook_active).
#
# No test can see whether a message is a correction, so this matches wording: it is a net, and it will miss a correction
# worded another way. Output is the hook's JSON on stdout, or nothing. It always exits 0, so a fault here never stops work.
input=$(cat)
case "$input" in
  *'"stop_hook_active":true'* | *'"stop_hook_active": true'*) exit 0 ;;
  *) ;;
esac
command -v jq >/dev/null 2>&1 || exit 0
transcript=$(printf '%s' "$input" | jq -r '.transcript_path // empty' 2>/dev/null | tr '\\' '/' | tr -d '\r')
[ -f "$transcript" ] || exit 0

# The line where this turn began: the last user line that is not a tool result.
turn_line=$(grep -n '"type":"user"' "$transcript" | grep -v 'tool_result' | tail -1 | cut -d: -f1)
[ -n "$turn_line" ] || exit 0

# Andrew's words in that message: a string, or the text blocks of a list.
said=$(sed -n "${turn_line}p" "$transcript" |
  jq -r '.message.content | if type == "string" then . else map(.text? // "") | join(" ") end' 2>/dev/null)
printf '%s' "$said" | grep -q -i -E 'unacceptable|you should have|again and again|same mistakes?|keeps? (on )?(happening|making)|you (keep|continue) (to )?(ignor|mak|break)|not following|ignor(e|ed|ing) (the |explicit|documented|written)|i told you|stop making' || exit 0

# The reply since: the text of every assistant message after that line.
reply=$(tail -n +"$turn_line" "$transcript" |
  jq -rR 'fromjson? | select(.type == "assistant") | .message.content[]? | select(.type == "text") | .text' 2>/dev/null)
printf '%s' "$reply" | grep -q -i 'review' && exit 0

printf '%s' '{"decision":"block","reason":"CONTEXT.md section 1.1: Andrew corrected something in the message that began this turn, and the reply does not offer a review. End the reply with one line offering it (what went wrong, the proposed capture and its rung; he says go before anything is written). If this was not a correction, say so in the reply instead."}'
exit 0
