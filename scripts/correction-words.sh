#!/bin/sh
# correction-words.sh - what check-review-offered.sh and check-records-current.sh share: where a turn began, and whether
# the message that began it is worded as a correction (ID-913, ID-1226). Sourced by them, never run. It matches wording,
# so it is a net: a politely worded correction goes through. "Ignore the ..." alone is a request, not a correction (ID-1280).

CORRECTION_WORDS='unacceptable|you should have|again and again|same mistakes?|keeps? (on )?(happening|making)|you (keep|continue) (to )?(ignor|mak|break)|not following|ignor(ed|ing) the |ignor(e|ed|ing) (explicit|documented|written)|i told you|stop making'

# The line of transcript $1 where this turn began: the last user line that is not a tool result.
turn_line() {
  tl_file="$1"
  grep -n '"type":"user"' "$tl_file" | grep -v 'tool_result' | tail -1 | cut -d: -f1
}

# The words of the message on line $2 of transcript $1, a string or the text blocks of a list, when a person sent it.
# Nothing when the harness did: a memory summary, a hook's own output, a job's notification or an agent's report. On
# 2026-12-27 a summary that quoted an old correction was read as a new one.
sent_words_on() {
  sw_file="$1"
  sw_line="$2"
  sed -n "${sw_line}p" "$sw_file" | jq -r 'select((.isCompactSummary or .isMeta) | not) | select((.origin.kind // "human") == "human")
    | .message.content | if type == "string" then . else map(.text? // "") | join(" ") end' 2>/dev/null
}

# Whether the text on stdin is worded as a correction.
is_correction() { grep -q -i -E "$CORRECTION_WORDS"; }
