#!/bin/sh
# scripts/release-lib.sh - what the release preflight and the release driver share (ID-982). Sourced by them, never run.
#
# Everything here reads or says; nothing changes a repository or a store.

REPO="${GITHUB_REPOSITORY:-ExponentiallyDigital/cfg-pia-wg}"
SONAR_KEY="${SONAR_KEY:-ExponentiallyDigital_cfg-pia-wg}"

# gh with the login's own token. A GITHUB_TOKEN or GH_TOKEN in the environment overrides the login, and the one on Andrew's PC is a
# token for the pin updates that cannot review deployments, so the approval of build 620 was refused with a 403 (ID-981).
# AI_AGENT and CLAUDECODE go too: with them gh adds "hint:" advice for a coding agent, which buried a script's own lines on
# build 621 (ID-988).
login_gh() { env -u GITHUB_TOKEN -u GH_TOKEN -u AI_AGENT -u CLAUDECODE gh "$@"; }

say() { printf '%s %s\n' "$(date -u +%H:%M:%S)" "$*"; }

# A read of GitHub, tried up to five times: one "error connecting to api.github.com" ended the watch of pull request 119
# (ID-1140, and the driver and the preflight with ID-1143). For reads only: a command that changes something is never repeated.
read_gh() {
  t=1
  while :; do
    out=$(login_gh "$@") && { printf '%s\n' "$out"; return 0; }
    [ "$t" -lt 5 ] || return 1
    t=$((t + 1))
    sleep "${INTERVAL:-${WATCH_INTERVAL:-20}}"
  done
}

# Whether run $1, read as ended, is running again: rerun_unacquired.yml, or a person, started a re-run between two looks. Every
# later look then shows the new attempt, with no log and none of the old one's annotations, so this is asked before either is
# judged (ID-1098: on 2026-12-24 watch-pr.sh stopped with an empty log while the re-run was starting).
rerun_started() {
  now=$(read_gh run view "$1" --repo "$REPO" --json status --jq .status 2>/dev/null)
  [ -n "$now" ] && [ "$now" != "completed" ] || return 1
  say "run $1: a re-run has already started, so watching on"
}

# Whether run $1 has a job that no runner took. GitHub says so only in an annotation: the job never started, so it has no log,
# and a search of the failed jobs' log never found it (ID-1083).
no_runner() { read_gh run view "$1" --repo "$REPO" 2>/dev/null | grep -q 'was not acquired by Runner'; }

# Re-runs the failed jobs of run $1 for want of a runner, on its first four attempts, the bound rerun_unacquired.yml keeps too.
# That workflow may have re-run it already, and then the refusal is nothing to stop on.
rerun_for_runner() {
  attempt=$(read_gh run view "$1" --repo "$REPO" --json attempt --jq .attempt)
  [ "${attempt:-99}" -le 4 ] || return 1
  say "run $1: no runner took a job (attempt $attempt of 5): re-running its failed jobs"
  login_gh run rerun "$1" --repo "$REPO" --failed && return 0
  [ "$(read_gh run view "$1" --repo "$REPO" --json status --jq .status)" != "completed" ]
}

# Says, once for each, which steps of run $1 are running well past their recorded times (scripts/ci-data/ci-step-times.csv). It only says:
# nothing is cancelled for being slow (ID-1241, after a step ran 17 minutes against a usual one and only Andrew noticed).
SLOW_SAID=""
slow_steps() {
  # Windows has a python3 that only opens the Store, so the one used is one that runs.
  py=python3
  "$py" -c "" >/dev/null 2>&1 || py=python
  slow_now=$(read_gh run view "$1" --repo "$REPO" --json workflowName,jobs 2>/dev/null | "$py" "$(dirname "$0")/ci-job-times.py" --slow - 2>/dev/null)
  while IFS= read -r slow_line; do
    slow_key="$1 ${slow_line%% has run *}"
    [ -n "$slow_line" ] || continue
    case "$SLOW_SAID" in *"<$slow_key>"*) continue ;; esac
    SLOW_SAID="$SLOW_SAID<$slow_key>"
    say "SLOW STEP in run $1, left running: $slow_line"
  done <<EOF
$slow_now
EOF
}

# Names each job that has begun to fail far more than it did, from the record ci-job-times.py keeps (ID-1248).
failing_more() {
  py=python3
  "$py" -c "" >/dev/null 2>&1 || py=python
  "$py" "$(dirname "$0")/ci-job-times.py" --trend 2>/dev/null | while IFS= read -r failing_line; do say "FAILING MORE: $failing_line"; done
}

# The newest release block of the CHANGELOG on stdin, its header line included.
newest_block() {
  awk '/^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] v[0-9.]+ build [0-9]+ - / { if (n++) exit } n'
}

# VERSION+BUILD from the first release header on stdin, nothing when there is none.
block_version() {
  sed -n -E 's/^[0-9]{4}-[0-9]{2}-[0-9]{2} v([0-9.]+) build ([0-9]+) - .*$/\1+\2/p' | head -n 1
}

# VERSION+BUILD from the `version:` line of a pubspec on stdin.
pubspec_version() {
  sed -n -E 's/^version: *([0-9.]+\+[0-9]+).*$/\1/p' | head -n 1
}

# The characters (not the bytes) in the ```play fence of the release block on stdin, as Play counts them: the fence's lines joined by
# newlines. -1 when the block has no fence. A character is a byte that is not a UTF-8 continuation byte. $1 is "-es" and the like
# for another language's fence (ID-1097), nothing for the English one.
play_fence_chars() {
  block=$(cat)
  opens="^\`\`\`play${1:-}[ \t]*\$"
  if ! printf '%s\n' "$block" | grep -q "^\`\`\`play${1:-}[[:space:]]*\$"; then echo -1; return; fi
  fence=$(printf '%s\n' "$block" | awk -v opens="$opens" '$0 ~ opens { f = 1; next } /^```[ \t]*$/ { if (f) exit } f')
  bytes=$(printf '%s' "$fence" | wc -c | tr -d ' ')
  cont=$(printf '%s' "$fence" | LC_ALL=C tr -cd '\200-\277' | wc -c | tr -d ' ')
  echo $((bytes - cont))
}

# The codes of the languages other than English that have a store listing, one a line, from languages.json on stdin.
store_languages() {
  sed -n -E 's/^ *"([a-zA-Z_]+)": *\{ *"storeFolder": *"[^"]+".*/\1/p'
}

# The highest version tag.
previous_tag() { git tag --list 'v*' --sort=-v:refname | head -n 1; }

# Whether anything a store listing is made from differs between two commits: the screenshots, or the text the two listing
# workflows send, in every language's folder (ID-1064: the Spanish text changed with no new picture, so no release would have
# published it).
LISTING_PATHS='play-store/screenshots app-store/screenshots play-store/description.md play-store/description_short.md
  play-store/*/description.md play-store/*/description_short.md play-store/*/screenshots app-store/listing.md app-store/description.md
  app-store/*/listing.md app-store/*/description.md app-store/*/screenshots lib/l10n/languages.json'
listings_changed() {
  # shellcheck disable=SC2086 # one path a word
  [ -n "$(git diff --name-only "$1" "$2" -- $LISTING_PATHS 2>/dev/null)" ]
}
