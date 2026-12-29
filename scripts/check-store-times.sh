#!/bin/sh
# check-store-times.sh - a store's approval time that Andrew gives is in scripts/ci-data/store-review-times.csv before the
# turn ends (ID-1312).
#
# A Claude Code Stop hook (.claude/settings.json), with the hook's JSON on stdin. By 2026-12-29 he had given these times
# for two months, and they were in four places, some of them only in the conversation. It blocks the stop once when the
# message that began the turn names a store, says something was approved, available or live, and has a clock time, and the
# CSV has not changed since the turn began.
#
# It matches wording, so it is a net: it can ask about a time that isn't a release's, and Claude then says so in the reply.
# It lets the stop through when it has already blocked this turn (stop_hook_active). It always exits 0, and says nothing
# when jq, the transcript or the repository is missing, so a fault here never stops work.
input=$(cat)
command -v jq >/dev/null 2>&1 || exit 0
[ "$(printf '%s' "$input" | jq -r '.stop_hook_active // false' 2>/dev/null | tr -d '\r')" = "true" ] && exit 0
lib=$(cd "$(dirname "$0")" && pwd)/correction-words.sh
root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
cd "$root" || exit 0
# shellcheck disable=SC1090 # correction-words.sh, checked as a file of its own: turn_line and sent_words_on
[ -f "$lib" ] && . "$lib" || exit 0

transcript=$(printf '%s' "$input" | jq -r '.transcript_path // empty' 2>/dev/null | tr '\\' '/' | tr -d '\r')
[ -f "$transcript" ] || exit 0
turn=$(turn_line "$transcript")
[ -n "$turn" ] || exit 0

said=$(sent_words_on "$transcript" "$turn" | tr '\r\n' '  ')
has() {
  pattern="$1"
  printf '%s' "$said" | grep -Eiq "$pattern"
}
has 'apple|app store|test ?flight|google|play (store|console|app)|[0-9]+[.][0-9]+[.][0-9]+' || exit 0
has 'approv|available|(is|was|went|now) live|completed|eligible for distribution' || exit 0
has '(^|[^0-9:])[0-9]{1,2}:[0-9]{2}([^0-9]|$)' || exit 0

began=$(sed -n "${turn}p" "$transcript" | jq -r '.timestamp // empty | sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601' 2>/dev/null | tr -d '\r')
case "$began" in '' | *[!0-9]*) exit 0 ;; *) ;; esac
data=scripts/ci-data/store-review-times.csv
changed=$(stat -c %Y "$data" 2>/dev/null) || changed=0
[ "$changed" -lt "$began" ] || exit 0

jq -nc --arg reason "ID-1312: Andrew's message gives a store time, and $data has not changed since. Add each one: python scripts/store_review_times.py add --store \"App Store|Google Play|TestFlight\" --version 0.8.N --build N --submitted <UTC> --available \"<his time, with its zone>\" --source \"Andrew, from the store's notice\". The script's header says which log line has the submission time. If it isn't a release's approval time, or is already there, say so in the reply." \
  '{decision: "block", reason: $reason}'
exit 0
