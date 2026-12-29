#!/bin/sh
# check-go-asked-alone.sh - the go is asked for in a question of its own (ID-1320).
#
# Rule (CONTEXT.md section 1.0.4): an approval of wording, translations or a design is not a go, so the two are asked for as
# separate questions. The sentence was written on 2026-12-29 and broken the same day: three questions asked for both, and
# Andrew's "All approved." could not count as the go, so he had to answer again.
#
# A Claude Code Stop hook (.claude/settings.json). It reads the hook's JSON on stdin, which names the session transcript, and
# blocks the stop once when one question in the last reply asks for an approval ("approve", "happy with") and for work to
# start or an item to move ("say go", "may I move", "so that I can put"). It lets the stop through when they are separate
# questions, and when it has already blocked this turn (stop_hook_active).
#
# It matches wording, so it is a net and will miss one worded another way. Output is the hook's JSON on stdout, or nothing. It
# always exits 0, so a fault here never stops work.
input=$(cat)
case "$input" in
  *'"stop_hook_active":true'* | *'"stop_hook_active": true'*) exit 0 ;;
  *) ;;
esac
command -v jq >/dev/null 2>&1 || exit 0
transcript=$(printf '%s' "$input" | jq -r '.transcript_path // empty' 2>/dev/null | tr '\\' '/' | tr -d '\r')
[ -f "$transcript" ] || exit 0

# The last thing Claude said, as one JSON string, then as text.
reply=$(tail -n 200 "$transcript" |
  jq -cR 'fromjson? | select(.type == "assistant") | .message.content[]? | select(.type == "text") | .text' 2>/dev/null |
  tail -n 1 | jq -r '.' 2>/dev/null | tr -d '\r')
[ -n "$reply" ] || exit 0

# One question a line. A blank line ends a sentence, and a full stop inside a name (CHANGELOG.md) doesn't.
questions=$(printf '%s\n' "$reply" |
  awk '/^[ \t]*$/ { print "." ; next } { print }' |
  sed 's/\.\([A-Za-z0-9]\)/_\1/g' | tr '\n' ' ' | grep -oE '[^.?!]*\?')

approval='approve|approval|happy with|ok with|okay with'
start='say go|your go|the go |(may|can|shall|should) i (now )?(start|begin|build|implement|move|close|commit|push|add|put|make|do)|so (that )?i can'
printf '%s\n' "$questions" | grep -iE "$approval" | grep -qiE "$start" || exit 0

printf '%s' '{"decision":"block","reason":"CONTEXT.md section 1.0.4: one question in this reply asks for an approval and for the go together, so his answer could not count as the go. Ask again as two separate questions, the approval in one and the go in the other."}'
exit 0
