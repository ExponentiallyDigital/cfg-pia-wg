#!/bin/sh
# dead-caches.sh - deletes the GitHub Actions caches of closed pull requests, deleted branches and finished releases (ID-1213).
#
#   sh scripts/dead-caches.sh             says what it would delete, and deletes nothing
#   sh scripts/dead-caches.sh --delete    deletes it
#
# A pull request's run reads the caches of its own ref and of `main`, so nobody can use another ref's once it is closed, and
# they push live ones out: on 26 December 2026 7.3 GB of them put the repository at 11.6 GB of its 10. dead_caches.yml runs it.
#
# Every cache is looked at, not only those of the pull request that just closed, so one missed is taken next time. A cache is
# deleted only when GitHub says its pull request is closed, answers 404 for its branch, or says its tag's release run passed
# (ID-1242: a tag's 2.6 GB can be read by no other run). Any other answer, and any other kind of ref, leaves it alone. A
# cache deleted by mistake would only be built again.
set -u
REPO="${GITHUB_REPOSITORY:-ExponentiallyDigital/cfg-pia-wg}"
mode=say
case "${1:-}" in '') ;; --delete) mode=delete ;; *) echo "usage: sh scripts/dead-caches.sh [--delete]" >&2; exit 2 ;; esac

work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT

# id, size in bytes, ref and key of each cache, parted by tabs.
gh api --paginate "repos/$REPO/actions/caches?per_page=100" \
  --jq '.actions_caches[] | [(.id | tostring), (.size_in_bytes | tostring), .ref, .key] | @tsv' >"$work/caches" || {
  echo "the caches could not be read, so nothing was deleted" >&2
  exit 1
}

# Whether ref $1 is dead: 0 when it is. Says why not when that isn't plain.
dead() {
  case "$1" in
    refs/pull/*/merge | refs/pull/*/head)
      number=${1#refs/pull/}
      number=${number%/*}
      state=$(gh api "repos/$REPO/pulls/$number" --jq .state 2>/dev/null)
      [ "$state" = "closed" ]
      ;;
    # GitHub gives a tag's caches this odd ref (seen 2026-12-27). A release run that has not passed can be run again.
    refs/heads/refs/tags/*)
      result=$(gh api "repos/$REPO/actions/workflows/release.yml/runs?branch=${1#refs/heads/refs/tags/}&event=push&per_page=1" \
        --jq '.workflow_runs[0].conclusion' 2>/dev/null)
      [ "$result" = "success" ]
      ;;
    refs/heads/*)
      # The answer's own code, since a failed read must not pass for a branch that is gone.
      gh api "repos/$REPO/git/ref/heads/${1#refs/heads/}" >"$work/answer" 2>&1 && return 1
      grep -q 'HTTP 404' "$work/answer"
      ;;
    *) return 1 ;;
  esac
}

cut -f3 "$work/caches" | sort -u >"$work/refs"
: >"$work/dead"
while IFS= read -r ref; do
  if dead "$ref" </dev/null; then
    printf '%s\n' "$ref" >>"$work/dead"
    echo "dead: $ref"
  else
    echo "kept: $ref"
  fi
done <"$work/refs"

failed=0
total=0
count=0
while IFS="$(printf '\t')" read -r id size ref key; do
  grep -Fxq -- "$ref" "$work/dead" || continue
  if [ "$mode" = delete ]; then
    if ! gh api -X DELETE "repos/$REPO/actions/caches/$id" </dev/null >/dev/null 2>"$work/answer"; then
      # Another run, or GitHub's own limit, may have taken it first.
      if grep -q 'HTTP 404' "$work/answer"; then continue; fi
      echo "could not delete $key of $ref: $(head -c 200 "$work/answer")" >&2
      failed=1
      continue
    fi
  fi
  count=$((count + 1))
  total=$((total + size / 1024))
done <"$work/caches"

verb="would delete"
[ "$mode" = say ] || verb="deleted"
echo "$verb $count cache(s), $((total / 1024)) MB, of $(wc -l <"$work/caches" | tr -d ' ') looked at"
exit "$failed"
