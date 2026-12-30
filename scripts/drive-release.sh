#!/bin/sh
# scripts/drive-release.sh - a release from the tag to a read-back of both stores, with the failure policy applied by the script (ID-982).
#
#   sh scripts/drive-release.sh BUILD [auto|yes|no] [STAGE]
#
# STAGE is `all` (the default), or one of `tag`, `listings`, `alpha`, `beta` and `production`, run in that order, for a release
# Andrew wants to look at on the way (ID-1211). Each stage checks that the one before it happened, and stops when it didn't:
# on 2026-12-26 the script could not wait for him, so the promotions were run by hand, and internal went straight to production.
#
# It can be started again with the same command, at any point (ID-1294): what GitHub already has is said and not done twice. Its
# own tag's run, a listing or a promotion still going is watched to its result, and only a release run of another tag or branch stops it.
#
# Run after the dev-to-main pull request is merged. BUILD is the build number in pubspec.yaml on origin/main. The second argument says
# whether the store listings are published: `auto` (the default) does it when a store screenshot or listing text differs from the previous tag.
# WATCH_INTERVAL is the seconds between looks (20), STALL_MINUTES how long any one run may take before the script stops (75).
#
# What it does, in order, each step printed:
#   1. checks BUILD is the version on origin/main, and that no other release run is queued or running; tags origin/main and pushes the tag;
#   2. watches the release run job by job, and re-runs its failed jobs once if the log shows a download error, an HTTP 429, a job no
#      runner took or a host that would not resolve; any other failure, or a second one, stops the script with the log's last lines.
#      A release run is never cancelled (BUILDING.md 2.1.10 step 5);
#   3. when the pictures or the listing text changed, publishes the App Store listing and then the Google Play listing, each watched to its result;
#   4. promotes internal to alpha, alpha to beta and beta to production on both stores, each run's title checked against the build
#      and track asked for, production approved once with the gh login, every run watched to its result;
#   5. reads back, from the production run's own log, that Play promoted the build and that the App Store sent it to App Review.
#   6. has the release's times emailed to Andrew by release_report.yml, once for each release, or the reason when it stops (ID-1340).
#      A report that can't be made or sent is said, and changes nothing about the release.
# It never cancels, never approves a run whose title is not the one it started, and does nothing it was not asked to after a stop.
set -u
. "$(dirname "$0")/release-lib.sh"
. "$(dirname "$0")/times-lib.sh"

BUILD="${1:-}"
LISTINGS="${2:-auto}"
STAGE="${3:-all}"
INTERVAL="${WATCH_INTERVAL:-20}"
STALL_MIN="${STALL_MINUTES:-75}"
# RERUN_CAUSES is in release-lib.sh, for watch-pr.sh too.
PROMOTE_CAUSES="$RERUN_CAUSES|HTTP 401|401 Client Error|status code 401"

# The report is worth making once there is a tag; before that nothing has been released.
REPORT=no
SCRIPTS=$(cd "$(dirname "$0")" && pwd)
TIMES_FILE=$(git rev-parse --show-toplevel 2>/dev/null)/.claude/script-times.tsv

# Starts the email of this release's times: $1 is why it stopped, or nothing when it is done.
report() {
  [ "$REPORT" = "yes" ] || return 0
  REPORT=no # so that a fault in here can't come back to it
  py=python3
  "$py" -c "" >/dev/null 2>&1 || py=python
  since=$(git log -1 --format=%cI "${prev:-$TAG}" 2>/dev/null)
  if ! r_local=$("$py" "$SCRIPTS/release_report.py" local --times "$TIMES_FILE" --build "$BUILD" ${since:+--since "$since"} ${1:+--stopped "$1"} 2>/dev/null) ||
    ! login_gh workflow run release_report.yml --repo "$REPO" --ref main -f build="$BUILD" -f tag="$TAG" -f local="$r_local" >/dev/null 2>&1; then
    say "note: the email of this release's times could not be started; the release itself is not affected"
    return 0
  fi
  say "the email of this release's times is on its way (release_report.yml)"
  [ -n "${1:-}" ] || note_time "Release report" "$(date +%s)" "sent $BUILD"
}

stop() {
  say "STOP: $*"
  report "$*"
  exit 1
}

[ -n "$BUILD" ] || { echo "usage: sh scripts/drive-release.sh BUILD [auto|yes|no] [all|tag|listings|alpha|beta|production]" >&2; exit 2; }
case "$LISTINGS" in auto | yes | no) ;; *) echo "the second argument is auto, yes or no" >&2; exit 2 ;; esac
case "$STAGE" in all | tag | listings | alpha | beta | production) ;; *) echo "the third argument is all, tag, listings, alpha, beta or production" >&2; exit 2 ;; esac

# Whether stage $1 is to be run now.
doing() { [ "$STAGE" = "all" ] || [ "$STAGE" = "$1" ]; }

# Ends a run of one stage, saying what comes next.
stage_done() {
  [ "$STAGE" = "$1" ] || return 0
  say "STAGE DONE: $1, for build $BUILD. Next, when Andrew is ready: $2"
  exit 0
}

latest_id() { read_gh run list --repo "$REPO" --workflow "$1" --limit 1 --json databaseId --jq '.[0].databaseId'; }

# The id of the first run of workflow $1 newer than $2, after looking for up to fifteen intervals; fails when none appears.
wait_new_run() {
  n=0
  while [ "$n" -lt 15 ]; do
    cur=$(latest_id "$1")
    if [ -n "$cur" ] && [ "$cur" != "$2" ]; then echo "$cur"; return 0; fi
    sleep "$INTERVAL"
    n=$((n + 1))
  done
  return 1
}

# Watches run $1, labelled $2, and says every change of its status or of its jobs that are not finished well. Returns when it is
# completed, with its conclusion in WATCH_CONCLUSION; stops the script when it runs longer than STALL_MIN minutes.
watch_run() {
  w_id=$1
  w_label=$2
  w_last=""
  w_start=$(date +%s)
  while :; do
    st=$(read_gh run view "$w_id" --repo "$REPO" --json status,conclusion --jq '"\(.status)|\(.conclusion)"') || stop "cannot read $w_label (run $w_id)"
    jobs=$(read_gh run view "$w_id" --repo "$REPO" --json jobs --jq '[.jobs[] | select(.status != "completed" or (.conclusion != "success" and .conclusion != "skipped")) | "\(.name | split(" / ") | last):\(.status):\(.conclusion)"] | join(" | ")' 2>/dev/null)
    cur="$st $jobs"
    if [ "$cur" != "$w_last" ]; then say "$w_label (run $w_id): $st${jobs:+ | $jobs}"; w_last=$cur; fi
    case "$st" in
      completed\|*) WATCH_CONCLUSION=${st#completed|}; return 0 ;;
    esac
    slow_steps "$w_id"
    if [ $(($(date +%s) - w_start)) -gt $((STALL_MIN * 60)) ]; then
      stop "$w_label (run $w_id) has run for more than $STALL_MIN minutes. Nothing was cancelled; read its steps with: gh run view $w_id --json jobs"
    fi
    sleep "$INTERVAL"
  done
}

# Watches run $1 ($2 its label) to a success, applying the policy: a failure on one of the causes $3 gets one re-run of the failed
# jobs; any other failure, or a second, stops the script with the last 40 lines of the failed jobs' log.
settle() {
  s_id=$1
  s_label=$2
  s_causes=$3
  s_rerun=0
  while :; do
    watch_run "$s_id" "$s_label"
    if [ "$WATCH_CONCLUSION" = "success" ]; then say "$s_label: passed"; return 0; fi
    if rerun_started "$s_id"; then sleep "$INTERVAL"; continue; fi
    s_log=$(failed_log "$s_id")
    # A run with no log at all and a job no runner took is re-run up to four times (ID-1083).
    if [ -z "$s_log" ] && { { no_runner "$s_id" && rerun_for_runner "$s_id"; } || rerun_started "$s_id"; }; then sleep "$INTERVAL"; continue; fi
    if [ "$s_rerun" -eq 0 ] && worth_rerun "$s_log" "$s_causes"; then
      say "$s_label failed on a cause worth one re-run (a download error, a 429, an unresolved host, or Apple's 401): re-running its failed jobs once"
      login_gh run rerun "$s_id" --repo "$REPO" --failed || stop "the re-run of $s_label could not be started"
      s_rerun=1
      sleep "$INTERVAL"
      continue
    fi
    say "the last lines of the step that failed first, in each failed job:"
    printf '%s\n' "$s_log"
    stop "$s_label ended '$WATCH_CONCLUSION'$([ "$s_rerun" -eq 1 ] && echo ' after its one re-run'), or on a cause the policy does not re-run. Nothing further was done; the log is above."
  done
}

# Whether workflow $1 has published since the release run was started. Both times are UTC in one form, which sorts as text.
listing_done() {
  since=$(read_gh run view "$rid" --repo "$REPO" --json createdAt --jq .createdAt) || stop "cannot read when the release run started"
  at=$(read_gh run list --repo "$REPO" --workflow "$1" --status success --limit 20 --json createdAt,displayTitle --jq '[.[] | select(.displayTitle | endswith("publish"))][0].createdAt') || stop "cannot read the runs of $1"
  [ -n "$at" ] && [ "$at" != "null" ] && awk -v a="$at" -v s="$since" 'BEGIN { exit !(a > s) }'
}

# Publishes with workflow $1 on main ($2 its label) and settles the run, unless it has been done since the release run started. A
# run still going is settled instead: one that only checks says so in its title, and one just started has no title of its own yet.
run_listing() {
  if listing_done "$1"; then say "$2 was already published at $at, after the release run started: it is not published again"; return 0; fi
  going=$(read_gh run list --repo "$REPO" --workflow "$1" --limit 10 --json databaseId,status,displayTitle \
    --jq '[.[] | select(.status != "completed" and (.displayTitle | test("check only|rehearse|list what is waiting") | not))][0].databaseId // empty') || stop "cannot read the runs of $1"
  if [ -n "$going" ]; then
    say "$2 is already being published by run $going: watching it"
    settle "$going" "$2" "$RERUN_CAUSES"
    return 0
  fi
  before=$(latest_id "$1")
  login_gh workflow run "$1" --repo "$REPO" --ref main -f build="$BUILD" || stop "could not start $1"
  id=$(wait_new_run "$1" "$before") || stop "no run of $1 appeared after it was started"
  settle "$id" "$2" "$RERUN_CAUSES"
}

# Approves the production run $1 once it waits, with the login's own token, and nothing else.
approve() {
  a_id=$1
  n=0
  while [ "$n" -lt 15 ]; do
    waiting=$(read_gh api "repos/$REPO/actions/runs/$a_id/pending_deployments" --jq 'length' 2>/dev/null)
    [ "${waiting:-0}" -gt 0 ] && break
    [ "$(read_gh run view "$a_id" --repo "$REPO" --json status --jq .status 2>/dev/null)" != "completed" ] || break
    sleep "$INTERVAL"
    n=$((n + 1))
  done
  if [ "${waiting:-0}" -eq 0 ]; then
    say "run $a_id is not waiting for an approval, so none is given"
    return 0
  fi
  env_id=$(read_gh api "repos/$REPO/actions/runs/$a_id/pending_deployments" --jq '.[0].environment.id') || stop "could not read the environment run $a_id waits for"
  if login_gh api -X POST "repos/$REPO/actions/runs/$a_id/pending_deployments" -F "environment_ids[]=$env_id" -f state=approved \
    -f comment="Release of build $BUILD asked for by Andrew" >/dev/null 2>"${TMPDIR:-/tmp}/drive-release-approve.$$"; then
    say "production approved for run $a_id with the gh login"
  else
    stop "the approval of run $a_id was refused: $(head -c 200 "${TMPDIR:-/tmp}/drive-release-approve.$$")"
  fi
  rm -f "${TMPDIR:-/tmp}/drive-release-approve.$$"
}

# The ids of the runs in $runs with the exact title $1 that match the state $2 (going or passed), newest first.
runs_titled() {
  printf '%s\n' "$runs" | awk -F'|' -v t="$1" -v s="$2" '
    { title = $0; sub(/^[^|]*[|][^|]*[|][^|]*[|]/, "", title) }
    title == t && ((s == "going" && $2 != "completed") || (s == "passed" && $2 == "completed" && $3 == "success")) { print $1 }'
}

# Looks for the promotion of BUILD from $1 to $2 that GitHub already has. Returns 0 when it has passed on both stores, with the
# ids of its runs in PROMOTE_ID, and 1 when it is still to be started. One still going is settled first; one that passed on only
# one store stops the script, since whether to finish it is for Andrew.
already_promoted() {
  p_title="Promote build $BUILD - $1 to $2"
  while :; do
    n=0
    while :; do
      runs=$(read_gh run list --repo "$REPO" --workflow promote.yml --limit 50 --json databaseId,status,conclusion,displayTitle \
        --jq '.[] | "\(.databaseId)|\(.status)|\(.conclusion)|\(.displayTitle)"') || stop "cannot read the promotions made so far"
      # A run just started has the workflow's name until GitHub gives it its own (ID-1001), so it can't be told yet.
      untitled=$(runs_titled "Promote release" going | head -n 1)
      [ -n "$untitled" ] || break
      [ "$n" -lt 15 ] || stop "run $untitled is titled 'Promote release', so whether it is this promotion can't be told: it is left alone and nothing is started"
      sleep "$INTERVAL"
      n=$((n + 1))
    done
    p_going=$({ runs_titled "$p_title" going; runs_titled "$p_title (Google Play only)" going; runs_titled "$p_title (App Store only)" going; } | head -n 1)
    [ -n "$p_going" ] || break
    say "build $BUILD is already being promoted from $1 to $2 by run $p_going: watching it"
    case "$2" in *PRODUCTION*) approve "$p_going" ;; esac
    settle "$p_going" "the promotion $1 to $2" "$PROMOTE_CAUSES"
  done
  PROMOTE_ID=$(runs_titled "$p_title" passed | head -n 1)
  if [ -z "$PROMOTE_ID" ]; then
    p_play=$(runs_titled "$p_title (Google Play only)" passed | head -n 1)
    p_apple=$(runs_titled "$p_title (App Store only)" passed | head -n 1)
    [ -n "$p_play$p_apple" ] || return 1
    [ -n "$p_play" ] || stop "build $BUILD was promoted from $1 to $2 on the App Store only (run $p_apple), and Google Play is left. Nothing more was started: ask Andrew whether to finish it"
    [ -n "$p_apple" ] || stop "build $BUILD was promoted from $1 to $2 on Google Play only (run $p_play), and the App Store is left. Nothing more was started: ask Andrew whether to finish it"
    PROMOTE_ID="$p_play $p_apple"
  fi
  say "build $BUILD was already promoted from $1 to $2 (run $PROMOTE_ID): it is not promoted again"
}

# Promotes BUILD from track $1 to track $2 on both stores and settles the run, unless that has been done. The run's id is left in
# PROMOTE_ID, or two ids when each store had its own run.
promote() {
  if already_promoted "$1" "$2"; then return 0; fi
  before=$(latest_id promote.yml)
  login_gh workflow run promote.yml --repo "$REPO" -f build="$BUILD" -f source_track="$1" -f target_track="$2" -f stores=both -f dry_run=false \
    || stop "could not start the promotion $1 to $2"
  PROMOTE_ID=$(wait_new_run promote.yml "$before") || stop "no promotion run appeared after $1 to $2 was started"
  # GitHub names a new run after its workflow and applies promote.yml's run-name a few seconds later (ID-1001), so the
  # workflow's name is not yet an answer about what the run is.
  n=0
  while :; do
    title=$(read_gh run view "$PROMOTE_ID" --repo "$REPO" --json displayTitle --jq .displayTitle)
    if [ "$title" != "Promote release" ] || [ "$n" -ge 15 ]; then break; fi
    sleep "$INTERVAL"
    n=$((n + 1))
  done
  want="Promote build $BUILD - $1 to $2"
  case "$title" in
    "$want"*) ;;
    *) stop "run $PROMOTE_ID is titled '$title', not '$want': it was not started by this script, so it is left alone" ;;
  esac
  case "$2" in *PRODUCTION*) approve "$PROMOTE_ID" ;; esac
  settle "$PROMOTE_ID" "the promotion $1 to $2" "$PROMOTE_CAUSES"
}

# Stops unless BUILD has been promoted from $1 to $2 on both stores, by one run or by one for each store.
need_promoted() {
  titles=$(read_gh run list --repo "$REPO" --workflow promote.yml --status success --limit 50 --json displayTitle --jq '.[].displayTitle') || stop "cannot read the promotions made so far"
  done_title="Promote build $BUILD - $1 to $2"
  printf '%s\n' "$titles" | grep -Fxq "$done_title" && return 0
  printf '%s\n' "$titles" | grep -Fxq "$done_title (Google Play only)" && printf '%s\n' "$titles" | grep -Fxq "$done_title (App Store only)" && return 0
  stop "build $BUILD has no successful promotion from $1 to $2 on both stores, so $3 waits for it: sh scripts/drive-release.sh $BUILD $LISTINGS $2"
}

# Stops unless workflow $1 has published ($2 its label) since the release run was started.
need_listing() {
  listing_done "$1" ||
    stop "the store listings changed and $2 has not been published since the release run, so the promotions wait for it: sh scripts/drive-release.sh $BUILD $LISTINGS listings"
}

# ---- 1. the build, the tag ----
git fetch origin --tags --quiet || stop "git fetch origin failed"
spec=$(git show origin/main:pubspec.yaml | pubspec_version)
[ "${spec#*+}" = "$BUILD" ] || stop "build $BUILD was given, and pubspec.yaml on origin/main says '${spec}': the merge has not happened, or the build number is wrong"
TAG="v${spec%+*}"
prev=$(git tag --list 'v*' --sort=-v:refname | grep -vx "$TAG" | head -n 1)
busy=$(read_gh run list --repo "$REPO" --workflow release.yml --limit 10 --json status,headBranch,displayTitle \
  --jq "[.[] | select(.status != \"completed\" and .headBranch != \"$TAG\" and (.displayTitle | startswith(\"Early iPhone build\") | not))] | length")
[ "$busy" = "0" ] || stop "release.yml has '$busy' run(s) queued or running that are not $TAG's; one at a time (BUILDING.md 2.1.10 step 2)"
if git ls-remote --exit-code --tags origin "refs/tags/$TAG" >/dev/null 2>&1; then
  say "tag $TAG is already on origin; it is not made again"
elif ! doing tag; then
  stop "there is no tag $TAG on origin, so $STAGE waits for it: sh scripts/drive-release.sh $BUILD $LISTINGS tag"
else
  git tag "$TAG" origin/main && git push origin "$TAG" || stop "the tag $TAG could not be made and pushed"
  say "tagged origin/main as $TAG and pushed it"
fi

REPORT=yes
note_time "Release script" "$(date +%s)" "started $BUILD"

# ---- 2. the release run ----
rid=""
n=0
while [ "$n" -lt 15 ] && [ -z "$rid" ]; do
  # By its tag, so a trial build started later can't hide it (ID-1294).
  rid=$(read_gh run list --repo "$REPO" --workflow release.yml --branch "$TAG" --limit 1 --json databaseId --jq '.[0].databaseId // empty')
  if [ -z "$rid" ]; then sleep "$INTERVAL"; n=$((n + 1)); fi
done
[ -n "$rid" ] || stop "no release.yml run for $TAG appeared"
settle "$rid" "the release run" "$RERUN_CAUSES"
stage_done tag "sh scripts/drive-release.sh $BUILD $LISTINGS listings"

# ---- 3. the listings ----
do_listings=no
case "$LISTINGS" in
  yes) do_listings=yes ;;
  auto) if [ -n "$prev" ] && listings_changed "$prev" origin/main; then do_listings=yes; fi ;;
esac
if ! doing listings; then
  if [ "$do_listings" = "yes" ]; then
    need_listing app_store_listing.yml "the App Store listing"
    need_listing play_listing.yml "the Google Play listing"
  fi
elif [ "$do_listings" = "yes" ]; then
  say "the store listings changed since ${prev:-the first release}: publishing both listings, the App Store first (BUILDING.md 2.1.10 step 6)"
  run_listing app_store_listing.yml "the App Store listing"
  run_listing play_listing.yml "the Google Play listing"
else
  say "no store listing changed since ${prev:-the first release}: the listings are left as they are"
fi
stage_done listings "sh scripts/drive-release.sh $BUILD $LISTINGS alpha"

# ---- 4. the promotions ----
if doing alpha; then promote internal alpha; fi
stage_done alpha "sh scripts/drive-release.sh $BUILD $LISTINGS beta"
[ "$STAGE" != "beta" ] || need_promoted internal alpha beta
if doing beta; then promote alpha beta; fi
stage_done beta "sh scripts/drive-release.sh $BUILD $LISTINGS production"
[ "$STAGE" != "production" ] || need_promoted alpha beta production
promote beta '** PRODUCTION **'
PROD_ID=$PROMOTE_ID

# ---- 5. the read-back ----
prod_log=$(for p_id in $PROD_ID; do read_gh run view "$p_id" --repo "$REPO" --log 2>&1; done)
play_line=$(printf '%s\n' "$prod_log" | grep -E "Google Play: build $BUILD .*promoted from beta to production" | head -n 1 | sed -E 's/^.*(Google Play: )/\1/')
apple_line=$(printf '%s\n' "$prod_log" | grep -E "App Store: build $BUILD .*sent to App Review" | head -n 1 | sed -E 's/^.*(App Store: )/\1/')
[ -n "$play_line" ] || stop "the production run passed, but its log has no 'build $BUILD promoted from beta to production' line from Google Play, so production is not confirmed"
[ -n "$apple_line" ] || stop "the production run passed, but its log has no 'build $BUILD sent to App Review' line from the App Store, so the review is not confirmed"
say "$play_line"
say "$apple_line"
say "RELEASE DONE: $TAG (build $BUILD) is in production on Google Play and sent to App Review; the App Store releases it when Apple approves"

# ---- 6. the email, once for each release: this script can be started again after everything has passed ----
if ! grep -q "	Release report	sent $BUILD\$" "$TIMES_FILE" 2>/dev/null; then
  report
  # Its line in scripts/ci-data/release-times.csv, so that two releases can be compared. It goes with the next commit.
  facts=$(mktemp)
  if ! "$py" "$SCRIPTS/release_report.py" gather --build "$BUILD" --tag "$TAG" --out "$facts" >/dev/null 2>&1 ||
    ! "$py" "$SCRIPTS/release_report.py" record "$facts" --local "$r_local" --out "$(git rev-parse --show-toplevel)/scripts/ci-data/release-times.csv" >/dev/null 2>&1; then
    say "note: this release's line could not be added to scripts/ci-data/release-times.csv"
  fi
  rm -f "$facts"
fi
exit 0
