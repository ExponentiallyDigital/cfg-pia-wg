#!/bin/sh
# scripts/watch-pr.sh - a pull request's checks, read job by job and step by step, with the failure policy applied (ID-982).
#
#   sh scripts/watch-pr.sh PR_NUMBER
#
# WATCH_INTERVAL is the seconds between looks (20), STALL_MINUTES how long the checks may take before the script stops (75).
#
# The policy, from build 620's pull request (2026-12-21), where the iOS simulator job's test step failed at its 20-minute limit and the
# job then spent another 20 minutes in clean-up steps on a stalled runner, while the polling counted pending checks and waited:
#   - a step runs well past its recorded times: it is named, once, and left running (ID-1241);
#   - a job has begun to fail far more than it did: it is named at the start, from the record of every attempt (ID-1248);
#   - a step has failed while its job is still running: the run is cancelled and its failed jobs re-run, once. A pull request's checks
#     publish nothing, so cancelling is safe here; a release run is never cancelled (BUILDING.md 2.1.10 step 5);
#   - the run ends in failure on a download error, an HTTP 429 or an unresolved host: its failed jobs are re-run, once;
#   - no runner took a job, and there is no log: its failed jobs are re-run, up to four times (ID-1083);
#   - anything else, or a second failure after the one re-run: the script stops, naming the jobs and printing the last 40 lines of the log;
#   - the run passed: it waits for every other check of the pull request (SonarCloud, CodeQL) to pass too, and says so.
set -u
. "$(dirname "$0")/release-lib.sh"

PR="${1:-}"
INTERVAL="${WATCH_INTERVAL:-20}"
STALL_MIN="${STALL_MINUTES:-75}"

stop() { say "STOP: $*"; exit 1; }
[ -n "$PR" ] || { echo "usage: sh scripts/watch-pr.sh PR_NUMBER" >&2; exit 2; }

oid=$(read_gh pr view "$PR" --repo "$REPO" --json headRefOid --jq .headRefOid) || stop "cannot read pull request $PR"
rid=""
n=0
while [ "$n" -lt 15 ] && [ -z "$rid" ]; do
  rid=$(read_gh run list --repo "$REPO" --workflow quality_and_security.yml --commit "$oid" --limit 1 --json databaseId --jq '.[0].databaseId' 2>/dev/null)
  if [ -z "$rid" ]; then sleep "$INTERVAL"; n=$((n + 1)); fi
done
[ -n "$rid" ] || stop "no quality_and_security.yml run appeared for the head of pull request $PR ($oid)"
say "pull request $PR: watching run $rid"

# A release's pull request has its iPhone app built now, beside the checks, by a run of its own that can be started again the moment
# GitHub has no Mac (ID-1345; Andrew, 2026-12-31: this script starts it, so that the weekly updates' pull requests use no Mac).
# The release of the same code sends that build. Without it the release builds its own, so nothing here stops the watch.
early_iphone() {
  about=$(read_gh pr view "$PR" --repo "$REPO" --json title,headRefName,baseRefName --jq '"\(.headRefName)>\(.baseRefName) \(.title)"' 2>/dev/null)
  tag=$(printf '%s\n' "$about" | sed -nE 's/^dev>main (v[0-9]+\.[0-9]+\.[0-9]+) build [0-9]+ - .*/\1/p')
  [ -n "$tag" ] || return 0
  made=$(read_gh run list --repo "$REPO" --workflow release.yml --commit "$oid" --limit 20 --json databaseId,displayTitle --jq '[.[] | select(.displayTitle | startswith("Early iPhone build"))][0].databaseId // empty' 2>/dev/null) || return 0
  if [ -n "$made" ]; then
    say "the early iPhone build of $tag is run $made"
  elif login_gh workflow run release.yml --repo "$REPO" --ref dev -f iphone_only=true -f dry_run=true -f tag_name="$tag" >/dev/null 2>&1; then
    say "the iPhone app of $tag is being built early, beside these checks (release.yml, iphone_only)"
  else
    say "note: the early iPhone build could not be started; the release builds the app itself"
  fi
}
early_iphone
failing_more

status_of() { read_gh run view "$rid" --repo "$REPO" --json status,conclusion --jq '"\(.status)|\(.conclusion)"'; }

# Waits for the run to be completed, after a cancel.
wait_completed() {
  k=0
  while [ "$k" -lt 30 ]; do
    case "$(status_of)" in completed\|*) return 0 ;; esac
    sleep "$INTERVAL"
    k=$((k + 1))
  done
  stop "run $rid did not finish cancelling"
}

rerun_done=0
start=$(date +%s)
last=""
while :; do
  st=$(status_of) || stop "cannot read run $rid"
  # Jobs that are still running although one of their steps has failed.
  stuck=$(read_gh run view "$rid" --repo "$REPO" --json jobs --jq '[.jobs[] | select(.status != "completed") | select([.steps[].conclusion] | any(. == "failure")) | .name] | join(", ")' 2>/dev/null)
  [ "$st $stuck" != "$last" ] && say "run $rid: $st${stuck:+ | a step has failed in a job still running: $stuck}"
  last="$st $stuck"

  case "$st" in completed\|*) ;; *) slow_steps "$rid" ;; esac

  if [ -n "$stuck" ]; then
    [ "$rerun_done" -eq 0 ] || stop "a step failed again in $stuck after the one re-run; nothing more was done"
    say "cancelling run $rid and re-running its failed jobs once: the step is not going to recover, and the job would go on until its own limit"
    login_gh run cancel "$rid" --repo "$REPO" || stop "run $rid could not be cancelled"
    wait_completed
    login_gh run rerun "$rid" --repo "$REPO" --failed || stop "the re-run of run $rid could not be started"
    rerun_done=1
    sleep "$INTERVAL"
    continue
  fi

  case "$st" in
    completed\|success)
      bad=$(login_gh pr checks "$PR" --repo "$REPO" --json bucket --jq '[.[] | select(.bucket != "pass" and .bucket != "skipping")] | length' 2>/dev/null)
      if [ "${bad:-1}" = "0" ]; then say "pull request $PR: every check passed"; exit 0; fi
      ;;
    completed\|*)
      if rerun_started "$rid"; then sleep "$INTERVAL"; continue; fi
      log=$(failed_log "$rid")
      if [ -z "$log" ] && { { no_runner "$rid" && rerun_for_runner "$rid"; } || rerun_started "$rid"; }; then sleep "$INTERVAL"; continue; fi
      if [ "$rerun_done" -eq 0 ] && worth_rerun "$log" "$RERUN_CAUSES"; then
        say "run $rid failed on a cause worth one re-run: re-running its failed jobs once"
        login_gh run rerun "$rid" --repo "$REPO" --failed || stop "the re-run of run $rid could not be started"
        rerun_done=1
        sleep "$INTERVAL"
        continue
      fi
      say "the last lines of the step that failed first, in each failed job:"
      printf '%s\n' "$log"
      stop "run $rid ended '${st#completed|}'$([ "$rerun_done" -eq 1 ] && echo ' after its one re-run'), or on a cause the policy does not re-run. Nothing further was done."
      ;;
  esac

  if [ $(($(date +%s) - start)) -gt $((STALL_MIN * 60)) ]; then
    stop "the checks of pull request $PR have run for more than $STALL_MIN minutes; read the steps with: gh run view $rid --json jobs"
  fi
  sleep "$INTERVAL"
done
