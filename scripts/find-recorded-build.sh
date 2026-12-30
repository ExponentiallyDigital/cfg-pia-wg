#!/bin/sh
# find-recorded-build.sh - finds and writes what an earlier release run recorded for a source tree (ID-685).
#
# A release run on dev records two things against the source tree it ran on, as artifacts named with the
# tree's hash (`git rev-parse HEAD^{tree}`): that the quality and security checks passed ("verified-TREE"),
# and the signed iOS build with its SBOM ("cfg-pia-wg-ios-signed-TREE"). A merge of dev into main has the same
# tree as dev's last commit, so the tag run on it finds both and neither runs the checks again nor compiles
# iOS again. Nothing is taken that cannot be trusted: the artifact must come from a run of release.yml that
# succeeded on dev, on main or on a tag, which only someone who can push there can make.
#
# Usage:
#   find-recorded-build.sh verified                 print verified=true|false to $GITHUB_OUTPUT (tag runs only)
#   find-recorded-build.sh record-verified DIR      write DIR/verified.txt and RECORD_NAME to $GITHUB_ENV
#   find-recorded-build.sh signed-ios DIR           download a recorded signed iOS build into DIR, and print
#                                                   found=true|false and tree=TREE to $GITHUB_OUTPUT (tag runs only)
#   find-recorded-build.sh tree                     print the tree hash
#   find-recorded-build.sh wait-early [TRIES] [SECONDS]
#                                                   waits while an early iPhone build of this tree is going (tag runs only)
# Needs git, and gh with GITHUB_REPOSITORY and GH_TOKEN (the token's actions: read) for the finding modes. IS_TAG
# is "true" for a tag run: any other run finds nothing, so a trial build or manual run always checks and builds.
# Exit 0 always for a finding mode (not found is an answer, not an error); 2 for a bad call.

MODE="$1"
DIR="$2"
OUT="${GITHUB_OUTPUT:-/dev/stdout}"

tree() { git rev-parse 'HEAD^{tree}'; }

# The id of the newest successful, unexpired, trusted release.yml run that kept artifact $1, or nothing.
trusted_run() {
  gh api "repos/$GITHUB_REPOSITORY/actions/artifacts?name=$1&per_page=20" \
    --jq '.artifacts[] | select(.expired == false) | "\(.workflow_run.id) \(.workflow_run.head_branch)"' 2> /dev/null |
    while read -r RUN BRANCH; do
      [ -n "$RUN" ] || continue
      case "$BRANCH" in
        dev | main | v*) ;;
        *) continue ;;
      esac
      WHAT="$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$RUN" --jq '"\(.path) \(.conclusion)"' 2> /dev/null)"
      if [ "$WHAT" = ".github/workflows/release.yml success" ]; then
        echo "$RUN"
        break
      fi
    done
}

# "ID STATUS CONCLUSION ATTEMPT" of the newest early iPhone build of tree $1 (ID-1345), or nothing.
early_run() {
  gh api "repos/$GITHUB_REPOSITORY/actions/workflows/release.yml/runs?branch=dev&event=workflow_dispatch&per_page=20" \
    --jq '.workflow_runs[] | select(.display_title | startswith("Early iPhone build")) | "\(.head_commit.tree_id) \(.id) \(.status) \(.conclusion) \(.run_attempt)"' 2> /dev/null |
    sed -n "s/^$1 //p" | head -n 1
}

case "$MODE" in
  wait-early)
    # A build started beside the pull request's checks may still be waiting for a Mac. Waiting for it here costs a Linux machine;
    # starting another on a Mac would only queue behind it. One that failed is given three minutes to be started again, as
    # rerun_unacquired.yml does when no Mac came, up to its fifth attempt.
    TRIES="${2:-140}"
    PAUSE="${3:-30}"
    [ "$IS_TAG" = "true" ] || exit 0
    T="$(tree)"
    I=1
    FAILED=0
    while [ "$I" -le "$TRIES" ]; do
      FOUND="$(early_run "$T")"
      # shellcheck disable=SC2086 # four words
      set -- $FOUND
      if [ -z "$FOUND" ]; then
        echo "No early iPhone build of tree $T was started."
        exit 0
      fi
      if [ "$2" = "completed" ]; then
        [ "$3" != "success" ] || { echo "The early iPhone build, run $1, passed."; exit 0; }
        FAILED=$((FAILED + 1))
        if [ "$FAILED" -gt 6 ] || [ "$4" -ge 5 ]; then
          echo "The early iPhone build, run $1, ended '$3' on attempt $4 and was not started again."
          exit 0
        fi
      else
        FAILED=0
      fi
      [ $((I * PAUSE % 60)) -lt "$PAUSE" ] && echo "$((I * PAUSE / 60)) min: the early iPhone build, run $1, is '$2' on attempt $4"
      sleep "$PAUSE"
      I=$((I + 1))
    done
    echo "The early iPhone build was still going after $((TRIES * PAUSE / 60)) minutes, so it is not waited for."
    ;;
  tree)
    tree
    ;;
  record-verified)
    [ -n "$DIR" ] || { echo "usage: find-recorded-build.sh record-verified DIR" >&2; exit 2; }
    T="$(tree)"
    mkdir -p "$DIR"
    printf 'The quality and security checks passed for tree %s in run %s of %s.\n' "$T" "${GITHUB_RUN_ID:-unknown}" "${GITHUB_REPOSITORY:-unknown}" > "$DIR/verified.txt"
    echo "RECORD_NAME=verified-$T" >> "${GITHUB_ENV:-/dev/stdout}"
    ;;
  verified)
    T="$(tree)"
    if [ "$IS_TAG" != "true" ]; then
      echo "Not a tag run: the checks run."
      echo "verified=false" >> "$OUT"
      exit 0
    fi
    RUN="$(trusted_run "verified-$T")"
    if [ -n "$RUN" ]; then
      echo "The checks passed for tree $T in run $RUN, so they are not run again."
      echo "verified=true" >> "$OUT"
    else
      echo "No recorded pass for tree $T: the checks run."
      echo "verified=false" >> "$OUT"
    fi
    ;;
  signed-ios)
    [ -n "$DIR" ] || { echo "usage: find-recorded-build.sh signed-ios DIR" >&2; exit 2; }
    T="$(tree)"
    echo "tree=$T" >> "$OUT"
    if [ "$IS_TAG" != "true" ]; then
      echo "Not a tag run: iOS is built."
      echo "found=false" >> "$OUT"
      exit 0
    fi
    RUN="$(trusted_run "cfg-pia-wg-ios-signed-$T")"
    if [ -n "$RUN" ] && gh run download "$RUN" --repo "$GITHUB_REPOSITORY" --name "cfg-pia-wg-ios-signed-$T" --dir "$DIR" > /dev/null 2>&1 &&
      [ -f "$DIR/validated.txt" ] && ls "$DIR"/*.ipa > /dev/null 2>&1; then
      echo "A signed iOS build of tree $T, validated by Apple, is in run $RUN, so iOS is not built again."
      echo "found=true" >> "$OUT"
    else
      echo "No usable signed iOS build for tree $T: iOS is built."
      echo "found=false" >> "$OUT"
    fi
    ;;
  *)
    echo "usage: find-recorded-build.sh tree | verified | record-verified DIR | signed-ios DIR | wait-early [TRIES] [SECONDS]" >&2
    exit 2
    ;;
esac
exit 0
