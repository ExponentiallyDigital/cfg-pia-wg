#!/bin/sh
# check-release-driven.sh - a release is not left at the tag (ID-905).
#
# Rule (CONTEXT.md section 1, CLAUDE.md): a release Andrew asks for is driven to the end. A tag push only uploads to
# Play's internal track and TestFlight, so a turn that pushed a release tag and started no promote.yml run after it has
# left the release at the first step. It was broken on 2026-11-17 and again on 2026-12-18 (build 613), after being a
# sentence in CONTEXT.md since the first; CONTEXT.md section 1.1 says a rule broken twice as a sentence moves to a check.
#
# A Claude Code Stop hook (.claude/settings.json). It reads the hook's JSON on stdin, which names the session transcript,
# and blocks the stop once when, in the turn that is ending, a Bash or PowerShell call pushed a version tag
# (`git push ... vN.N.NN`) and no call after it ran `gh workflow run promote.yml` as a real run (not dry_run=true).
# It lets the stop through when the tag was pushed in an earlier turn, when no tag was pushed, and when it has already
# blocked this turn (stop_hook_active), so Andrew saying "don't promote" is never argued with twice: the reply says so.
#
# It reads a transcript, so it is a net, not a proof: a tag pushed by another route is not seen. Output is the hook's
# JSON on stdout, or nothing. It always exits 0, so a fault here never stops work.
input=$(cat)
case "$input" in
  *'"stop_hook_active":true'* | *'"stop_hook_active": true'*) exit 0 ;;
  *) ;;
esac
command -v jq >/dev/null 2>&1 || exit 0
transcript=$(printf '%s' "$input" | jq -r '.transcript_path // empty' 2>/dev/null | tr '\\' '/' | tr -d '\r')
[ -f "$transcript" ] || exit 0

calls='"name":"(Bash|PowerShell)"'
# Where a command starts: a line, or after ; & | ( or a shell word, with any VAR=value in front.
start='(^|[;&|(]|then |do |else )[[:space:]]*([A-Za-z_]+=[^[:space:]]*[[:space:]]+)*'
tag_push="${start}git push[^;&|]* v[0-9]+\\.[0-9]+\\.[0-9]+"

# The commands the Bash and PowerShell calls on transcript line $1 ran, and nothing else on it. One line can hold several
# calls: on 2026-12-20 a Write of a test that names a tag push shared a line with a Bash call, and was taken for the
# push (ID-956).
commands_on() {
  sed -n "${1}p" "$transcript" | jq -r '.message.content[]? | select(.type == "tool_use" and (.name == "Bash" or .name == "PowerShell")) | .input.command // empty' 2>/dev/null
}

# The line where this turn began: the last user line that is not a tool result.
turn_line=$(grep -n '"type":"user"' "$transcript" | grep -v 'tool_result' | tail -1 | cut -d: -f1)

# The last call in this turn that pushed a tag that exists here. A command that only mentions a tag push (a test, an echo)
# names a tag nobody created, so it is not counted.
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
grep -n -E "$calls" "$transcript" | grep -E 'git push' | cut -d: -f1 >"$tmp"
tag_line=""
tag=""
while IFS= read -r n; do
  [ "$n" -gt "${turn_line:-0}" ] || continue
  t=$(commands_on "$n" | grep -o -E "$tag_push" | grep -o -E 'v[0-9]+\.[0-9]+\.[0-9]+' | tail -1)
  if git rev-parse -q --verify "refs/tags/$t" >/dev/null 2>&1; then
    tag_line=$n
    tag=$t
  fi
done <"$tmp"
[ -n "$tag_line" ] || exit 0

promoted=""
grep -n -E "$calls" "$transcript" | grep -E 'workflow run' | cut -d: -f1 >"$tmp"
while IFS= read -r n; do
  [ "$n" -ge "$tag_line" ] || continue
  if commands_on "$n" | grep -E "${start}gh workflow run[^;&|]*promote" | grep -q -v 'dry_run=true'; then promoted=$n; fi
done <"$tmp"
[ -z "$promoted" ] || [ "$promoted" -lt "$tag_line" ] || exit 0

printf '%s' "{\"decision\":\"block\",\"reason\":\"CONTEXT.md section 1: this turn pushed release tag ${tag:-a version tag} and no promote.yml run has been started since. A tag push only uploads to Play's internal track and TestFlight, so the release is at its first step. Start the promotion to every store and track Andrew named, from internal to production with stores=both and dry_run=false, and watch each promote run to its result before ending the turn. If Andrew said not to promote, or a step is unclear, say so in the reply instead: the reply must name each store's state and who acts on what event.\"}"
exit 0
