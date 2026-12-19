#!/bin/sh
# check-repo-gates.sh - the rules on GitHub that stand between a stolen login and a release are still there (ID-919).
#
# They are settings, not files, so no test in the repository can hold them and nobody is told when one is switched off.
# weekly_updates.yml runs this every Monday. It reads, and changes nothing:
#   - main: no force push, no deletion, changes by pull request, with the checks required
#   - dev: no force push, no deletion
#   - v* tags: made by an admin only, never moved or deleted
#   - store-upload and store-production: the environments the store keys live in, each limited to named branches and
#     tags, and production waiting for a person
#
# Needs gh, GH_TOKEN and GITHUB_REPOSITORY (owner/name). Exits 1 naming each thing that is missing.
set -u
REPO="${GITHUB_REPOSITORY:?set GITHUB_REPOSITORY to owner/name}"
BAD=0

ok() { echo "OK   $1"; }
missing() { echo "::error::$1"; BAD=1; }

# has <what> <words found> <word wanted>...
has() {
  WHAT="$1" FOUND=" $(echo "$2" | tr '\n' ' ') "
  shift 2
  for W in "$@"; do
    case "$FOUND" in
      *" $W "*) ok "$WHAT: $W" ;;
      *) missing "$WHAT has no \"$W\" rule (Settings > Rules > Rulesets)" ;;
    esac
  done
}

has "main" "$(gh api "repos/$REPO/rules/branches/main" --jq '.[].type')" deletion non_fast_forward pull_request required_status_checks
has "dev" "$(gh api "repos/$REPO/rules/branches/dev" --jq '.[].type')" deletion non_fast_forward

TAG_RULES=""
for ID in $(gh api "repos/$REPO/rulesets" --jq '.[] | select(.target == "tag" and .enforcement == "active") | .id'); do
  TAG_RULES="$TAG_RULES $(gh api "repos/$REPO/rulesets/$ID" --jq 'select(.conditions.ref_name.include | index("refs/tags/v*")) | .rules[].type')"
done
has "v* tags" "$TAG_RULES" creation update deletion

for E in store-upload store-production; do
  case "$(gh api "repos/$REPO/environments/$E" --jq '.deployment_branch_policy.custom_branch_policies' 2>/dev/null)" in
    true) ok "$E: limited to named branches and tags" ;;
    *) missing "the $E environment is missing, or open to every branch (Settings > Environments)" ;;
  esac
done
case "$(gh api "repos/$REPO/environments/store-production" --jq '[.protection_rules[].type] | index("required_reviewers") != null' 2>/dev/null)" in
  true) ok "store-production: waits for a person" ;;
  *) missing "store-production has no required reviewer (Settings > Environments)" ;;
esac
exit "$BAD"
