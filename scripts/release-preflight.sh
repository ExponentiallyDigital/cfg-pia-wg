#!/bin/sh
# scripts/release-preflight.sh - what has stopped a release before it reached the tag, checked before the merge (ID-982).
#
#   sh scripts/release-preflight.sh [PR_NUMBER] [REF]
#
# REF is what will be released: the commit on dev that the pull request carries, `origin/dev` by default. PR_NUMBER is the dev-to-main
# pull request, for the SonarCloud check; without it that check is reported as skipped and the rest run. Each check says `ok` or
# `FAIL` and the cause, every check runs, and the exit status is 1 if any failed. It reads and prints; it changes nothing.
#
# The checks, each from a way build 620 (2026-12-21) or an earlier release went wrong:
#   1. the gh login can read a run's pending deployments, which is what approving production needs (ID-981);
#   2. no release.yml run is queued or running (BUILDING.md 2.1.10 step 2);
#   3. pubspec.yaml's version and build are the newest CHANGELOG block's, and that block is no longer `in progress` (ID-983);
#   4. the block's ```play fence exists and is 500 characters or fewer (CONTEXT.md section 1);
#   5. SonarCloud shows no new issue and no new duplicated line on the pull request (CHANGE-PROCESS.md 8 step 5);
#   6. the store screenshots against the previous tag: a change makes both listing workflows part of the release (ID-979).
set -u
. "$(dirname "$0")/release-lib.sh"

PR="${1:-}"
REF="${2:-origin/dev}"
fails=0
ok() { say "ok:   $*"; }
fail() { say "FAIL: $*"; fails=$((fails + 1)); }
tmp=$(mktemp) || exit 2
trap 'rm -f "$tmp"' EXIT

# 1. the login can review deployments
if [ -n "${GITHUB_TOKEN:-}${GH_TOKEN:-}" ]; then say "note: GITHUB_TOKEN or GH_TOKEN is set in this shell; the checks and the approval take it away and use the gh login"; fi
run=$(login_gh run list --repo "$REPO" --workflow promote.yml --limit 1 --json databaseId --jq '.[0].databaseId' 2>"$tmp")
if [ -z "$run" ]; then
  fail "could not find a promote.yml run to test the gh login on: $(head -c 160 "$tmp")"
elif login_gh api "repos/$REPO/actions/runs/$run/pending_deployments" >/dev/null 2>"$tmp"; then
  ok "the gh login can read pending deployments (run $run), so it can approve production"
else
  fail "the gh login cannot read pending deployments of run $run, so it cannot approve production: $(head -c 160 "$tmp")"
fi

# 2. nothing else is releasing
busy=$(login_gh run list --repo "$REPO" --workflow release.yml --limit 10 --json status --jq '[.[] | select(.status != "completed")] | length' 2>"$tmp")
if [ "$busy" = "0" ]; then
  ok "no release.yml run is queued or running"
elif [ -z "$busy" ]; then
  fail "could not read the release.yml runs: $(head -c 160 "$tmp")"
else
  fail "release.yml has $busy run(s) queued or running; one at a time (BUILDING.md 2.1.10 step 2)"
fi

# 3 and 4. the version, the header and the play note, from the commit that will be released
changelog=$(git show "$REF:CHANGELOG.md" 2>"$tmp") || { fail "cannot read CHANGELOG.md at $REF: $(head -c 120 "$tmp")"; changelog=""; }
spec=$(git show "$REF:pubspec.yaml" 2>/dev/null | pubspec_version)
head_version=$(printf '%s\n' "$changelog" | block_version)
block=$(printf '%s\n' "$changelog" | newest_block)
if [ -z "$spec" ] || [ -z "$head_version" ]; then
  fail "no version could be read at $REF: pubspec.yaml says '${spec}', the newest CHANGELOG block says '${head_version}'"
elif [ "$spec" != "$head_version" ]; then
  fail "pubspec.yaml says $spec and the newest CHANGELOG block is $head_version at $REF; the release would be tagged from pubspec.yaml"
else
  ok "pubspec.yaml and the newest CHANGELOG block are both $spec"
fi
if printf '%s\n' "$block" | head -n 1 | grep -q ' - in progress'; then
  fail "the newest CHANGELOG block still says 'in progress' at $REF; its summary is the commit subject"
else
  ok "the newest CHANGELOG block has its summary"
fi
chars=$(printf '%s\n' "$block" | play_fence_chars)
if [ "$chars" = "-1" ]; then
  fail "the newest CHANGELOG block has no \`\`\`play fence, so Play would link to the changelog and show no note"
elif [ "$chars" -gt 500 ]; then
  fail "the play note is $chars characters; Play takes 500"
else
  ok "the play note is $chars characters, under Play's 500"
fi

# 5. SonarCloud on the pull request
if [ -z "$PR" ]; then
  say "skip: no pull request number given, so SonarCloud was not read"
elif ! curl -s "https://sonarcloud.io/api/project_pull_requests/list?project=$SONAR_KEY" | grep -q "\"key\":\"$PR\""; then
  # It answers "0 issues" for a pull request it has not read, so ask whether it has (ID-988).
  fail "SonarCloud has not analysed pull request $PR yet (or could not be asked): run this after watch-pr.sh says every check passed"
else
  issues=$(curl -s "https://sonarcloud.io/api/issues/search?componentKeys=$SONAR_KEY&pullRequest=$PR&resolved=false" | sed -n 's/.*"total":\([0-9]*\).*/\1/p' | head -n 1)
  dup=$(curl -s "https://sonarcloud.io/api/measures/component?component=$SONAR_KEY&pullRequest=$PR&metricKeys=new_duplicated_lines" | sed -n 's/.*"value":"\([0-9]*\)".*/\1/p' | head -n 1)
  if [ -z "$issues" ] || [ -z "$dup" ]; then
    fail "SonarCloud's answer for pull request $PR could not be read (issues '${issues}', new duplicated lines '${dup}')"
  elif [ "$issues" != "0" ] || [ "$dup" != "0" ]; then
    fail "SonarCloud shows $issues new issue(s) and $dup new duplicated line(s) on pull request $PR; both must be 0 before a merge"
  else
    ok "SonarCloud shows 0 new issues and 0 new duplicated lines on pull request $PR"
  fi
fi

# 6. the store screenshots
prev=$(previous_tag)
if [ -z "$prev" ]; then
  say "skip: no earlier version tag, so the screenshots were not compared"
elif pictures_changed "$prev" "$REF"; then
  say "note: the store screenshots changed since $prev, so both listing workflows are part of this release (BUILDING.md 2.1.10 step 6); drive-release.sh runs them"
else
  ok "no store screenshot changed since $prev"
fi

if [ "$fails" -eq 0 ]; then say "PREFLIGHT PASSED"; exit 0; fi
say "PREFLIGHT FAILED: $fails problem(s) above"
exit 1
