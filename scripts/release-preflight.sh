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
#      The pull request's title is that block's header, since GitHub names the merge and the release run by it (ID-1339);
#   5. SonarCloud shows no new issue and no new duplicated line on the pull request (CHANGE-PROCESS.md 8 step 5);
#   6. the store screenshots against the previous tag: a change makes both listing workflows part of the release (ID-979);
#   7. Snyk's code scan shows nothing beyond scripts/snyk-known.txt, when code has changed since the previous tag (ID-1010);
#   8. the iPhone tests are recorded for ios/ and the packages as they are at REF, since no pull request check builds the
#      iPhone app (ID-1251).
set -u
. "$(dirname "$0")/release-lib.sh"
. "$(dirname "$0")/ios-record-lib.sh"
. "$(dirname "$0")/times-lib.sh"
preflight_began=$(date +%s)

PR="${1:-}"
REF="${2:-origin/dev}"
fails=0
ok() { say "ok:   $*"; }
fail() { say "FAIL: $*"; fails=$((fails + 1)); }
tmp=$(mktemp) || exit 2
trap 'rm -f "$tmp"' EXIT

# 1. the login can review deployments
if [ -n "${GITHUB_TOKEN:-}${GH_TOKEN:-}" ]; then say "note: GITHUB_TOKEN or GH_TOKEN is set in this shell; the checks and the approval take it away and use the gh login"; fi
run=$(read_gh run list --repo "$REPO" --workflow promote.yml --limit 1 --json databaseId --jq '.[0].databaseId' 2>"$tmp")
if [ -z "$run" ]; then
  fail "could not find a promote.yml run to test the gh login on: $(head -c 160 "$tmp")"
elif read_gh api "repos/$REPO/actions/runs/$run/pending_deployments" >/dev/null 2>"$tmp"; then
  ok "the gh login can read pending deployments (run $run), so it can approve production"
else
  fail "the gh login cannot read pending deployments of run $run, so it cannot approve production: $(head -c 160 "$tmp")"
fi

# 2. nothing else is releasing
busy=$(read_gh run list --repo "$REPO" --workflow release.yml --limit 10 --json status,displayTitle --jq '[.[] | select(.status != "completed" and (.displayTitle | startswith("Early iPhone build") | not))] | length' 2>"$tmp")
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
# And one in every other listed language (ID-1097).
for code in $(git show "$REF:lib/l10n/languages.json" 2>/dev/null | store_languages); do
  chars=$(printf '%s\n' "$block" | play_fence_chars "-$code")
  if [ "$chars" = "-1" ]; then
    fail "the newest CHANGELOG block has no \`\`\`play-$code fence, and that language has a store listing"
  elif [ "$chars" -gt 500 ]; then
    fail "the $code play note is $chars characters; Play takes 500"
  else
    ok "the $code play note is $chars characters"
  fi
done

if [ -n "$PR" ]; then
  title=$(read_gh pr view "$PR" --repo "$REPO" --json title --jq .title 2>/dev/null)
  want=$(printf '%s\n' "$block" | head -n 1 | sed -E 's/^[0-9]{4}-[0-9]{2}-[0-9]{2} //')
  if [ "$title" = "$want" ]; then
    ok "pull request $PR has the build's title"
  else
    fail "pull request $PR is titled '$title', and the build's title is '$want': the merge and the release run would carry the wrong one"
  fi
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
elif listings_changed "$prev" "$REF"; then
  say "note: the store listings changed since $prev, so both listing workflows are part of this release (BUILDING.md 2.1.10 step 6); drive-release.sh runs them"
else
  ok "no store listing changed since $prev"
fi

# 7. Snyk's code scan, for code changed since the last release. The free plan has 100 scans a month, so the same code is scanned once
#    and the result is kept under .git. A scan that cannot run is skipped, never failed: it must not hold up a release on its own.
known="${SNYK_KNOWN:-$(dirname "$0")/snyk-known.txt}"
snyk="${SNYK_BIN:-$(command -v snyk || echo "${LOCALAPPDATA:-}/snyk/vscode-cli/snyk-win.exe")}"
python=""
for p in python3 python; do
  if "$p" -c 'import json' >/dev/null 2>&1; then python="$p"; break; fi
done
reader=$(cd "$(dirname "$0")" && pwd)/snyk_findings.py

snyk_check() {
  if [ -n "$prev" ] && git diff --quiet "$prev" "$REF" -- lib scripts android ios; then
    ok "no code changed since $prev, so no Snyk scan was run"
    return
  fi
  if [ ! -x "$snyk" ]; then say "skip: the Snyk tool was not found, so no scan was run"; return; fi
  if [ -z "$python" ]; then say "skip: no Python to read Snyk's result with, so no scan was run"; return; fi
  key=$(git ls-tree "$REF" -- lib scripts android ios .snyk | git hash-object --stdin)
  cache="$(git rev-parse --git-common-dir)/snyk-scan/$key"
  if [ -f "$cache" ]; then
    say "note: this code was scanned before, so the saved result is used"
  else
    copy=$(mktemp -d) || { say "skip: no temporary folder for the Snyk scan"; return; }
    mkdir -p "${cache%/*}"
    if ! git archive "$REF" | tar -x -C "$copy"; then
      say "skip: could not make a copy of $REF to scan"
      rm -rf "$copy"
      return
    fi
    say "scanning a copy of $REF with Snyk, which uses one of this month's scans"
    (cd "$copy" && "$snyk" code test --json) >"$tmp" 2>&1
    status=$?
    rm -rf "$copy"
    # 0 is no finding and 1 is findings; anything else is a scan that did not happen.
    if [ "$status" -gt 1 ] || ! "$python" -I "$reader" <"$tmp" >"$cache.new"; then
      rm -f "$cache.new"
      say "skip: Snyk could not scan (exit $status): $(tr -s ' \r\n' '   ' <"$tmp" | head -c 160)"
      return
    fi
    tr -d '\r' <"$cache.new" >"$cache"
    rm -f "$cache.new"
  fi
  if [ ! -f "$known" ]; then fail "$known is missing, so Snyk's findings cannot be told apart from the known ones"; return; fi
  new=$(awk '
    FILENAME == ARGV[1] { if ($1 ~ /^[0-9]+$/) expected[$2 " " $3] = $1; next }
    { got[$1 " " $2]++ }
    END { for (k in got) if (got[k] > expected[k]) printf "%d %s; ", got[k] - expected[k], k }
  ' "$known" "$cache")
  if [ -n "$new" ]; then
    fail "Snyk found something new: ${new%; }. Fix it, or if it is harmless add it to scripts/snyk-known.txt with the reason"
  else
    ok "Snyk found nothing new in $(wc -l <"$cache" | tr -d ' ') finding(s)"
  fi
}
snyk_check

# 8. the iPhone tests, run on the MacBook
if ! ios_files=$(git ls-tree -r --name-only "$REF" -- ios 2>"$tmp"); then
  fail "could not read whether $REF has an iPhone app, so its tests can't be checked: $(head -c 160 "$tmp")"
elif [ -z "$ios_files" ]; then
  say "skip: there is no iPhone app at $REF"
elif record_fits "$(git rev-parse --show-toplevel)/$IOS_TESTS_RECORD" "$(ios_tests_digest_at "$REF")"; then
  ok "the iPhone tests are recorded for ios/ and the packages at $REF"
else
  fail "the iPhone tests are not recorded for ios/ and the packages at $REF: run sh scripts/ios-tests.sh with that commit checked out"
fi

if [ "$fails" -eq 0 ]; then note_time "Preflight" "$preflight_began" passed; say "PREFLIGHT PASSED"; exit 0; fi
say "PREFLIGHT FAILED: $fails problem(s) above"
exit 1
