#!/bin/sh
# open-bot-pr.sh - opens or updates one of the weekly pull requests from what a read-only job proposed (ID-922).
#
# weekly_updates.yml runs new upstream code: a new Flutter, new packages, new Gradle plugins, new helpers. Until build
# 617 it did so in a job holding a token that can push. Now the job that runs that code can only read, and leaves a
# patch, a title and a body behind; this script runs in a second job, which can write and runs nothing from upstream.
# What the first job leaves is not trusted: the branch must have the shape its kind has, and the patch may only modify
# files that kind is allowed to change. Anything else stops here, with nothing pushed.
#
# Usage: open-bot-pr.sh KIND DIR
#   KIND  flutter | packages | android-tools | helpers
#   DIR   holds branch.txt, change.patch, title.txt and body.md
# READY is "true" when every check of the first job passed, as the runner saw it (ID-1170): never a file that job wrote.
# Needs git in a checkout of dev, gh, GH_TOKEN and GITHUB_REPOSITORY. PUSH_URL overrides where it pushes, for the test.
# Exit 0: the pull request is open. Exit 1: the proposal was refused, or a step failed. Exit 2: a bad call.

KIND="$1"
DIR="$2"
[ -n "$DIR" ] && [ -d "$DIR" ] || { echo "usage: open-bot-pr.sh flutter|packages|android-tools|helpers DIR" >&2; exit 2; }
V='[0-9]+(\.[0-9]+)*'
LOCKS='android/([A-Za-z0-9_.-]+/)*[A-Za-z0-9_.-]+\.lockfile'
PINS='ios/(Runner\.xcodeproj/project\.xcworkspace|Runner\.xcworkspace)/xcshareddata/swiftpm/Package\.resolved'
case "$KIND" in
  flutter)
    BRANCHES="bot/flutter-$V"
    FILES='pubspec\.yaml|pubspec\.lock|THIRD-PARTY-NOTICES\.md'
    SUBJECT="Flutter, from the weekly check (ID-410)"
    ;;
  packages)
    BRANCHES='bot/weekly-packages'
    FILES="pubspec\.lock|THIRD-PARTY-NOTICES\.md|$LOCKS|$PINS"
    SUBJECT="Weekly package, lockfile and notices update (ID-411)"
    ;;
  android-tools)
    BRANCHES="bot/android-tools-$V-$V-$V"
    FILES="android/gradle/wrapper/gradle-wrapper\.properties|android/settings\.gradle\.kts|tool/android_tools\.dart|THIRD-PARTY-NOTICES\.md|$LOCKS"
    SUBJECT="Gradle, Android Gradle plugin and Kotlin, from the weekly check (ID-576)"
    ;;
  helpers)
    BRANCHES="bot/helpers-jq($V)?-mailsend(v?$V)?"
    FILES='lib/binary_installer\.dart'
    SUBJECT="Router helpers, from the weekly check (ID-834)"
    ;;
  *)
    echo "usage: open-bot-pr.sh flutter|packages|android-tools|helpers DIR" >&2
    exit 2
    ;;
esac
refuse() {
  echo "::error::the proposal was refused and nothing was pushed: $1"
  exit 1
}

for F in branch.txt change.patch title.txt body.md; do
  [ -f "$DIR/$F" ] || refuse "it has no $F"
done
# The whole file must be one line of the right shape: grep -x on a file with two lines would accept a good one beside a bad one.
BRANCH="$(cat "$DIR/branch.txt")"
[ "$(wc -l < "$DIR/branch.txt")" -le 1 ] || refuse "its branch name has more than one line"
printf '%s\n' "$BRANCH" | grep -qxE "$BRANCHES" || refuse "its branch name is not one a $KIND update has"

git apply --index "$DIR/change.patch" || refuse "its patch does not apply to dev"
[ -n "$(git diff --cached --name-only)" ] || refuse "its patch changes nothing"
# Only a change to a file that is there, its mode left alone: no new file, no deletion, no symbolic link, no new execute bit.
BAD="$(git diff --cached --raw --no-renames | awk '$5 != "M" || substr($1, 2) != $2 {print $NF}')"
[ -z "$BAD" ] || refuse "its patch adds, removes or changes the mode of $(printf '%s' "$BAD" | tr '\n' ' ')"
BAD="$(git diff --cached --name-only --no-renames | grep -vxE "$FILES")"
[ -z "$BAD" ] || refuse "a $KIND update may not change $(printf '%s' "$BAD" | tr '\n' ' ')"
# And only lines of the shapes the update really writes: the right file with the wrong line in it would still run (ID-1170).
BAD="$(git diff --cached -U0 --no-renames | sh "$(dirname "$0")/bot-patch-lines.sh")" ||
  refuse "it changes lines a $KIND update doesn't write: $(printf '%s' "$BAD" | head -5 | tr '\n' ' ')"

TITLE="$(head -n 1 "$DIR/title.txt" | cut -c1-200)"
[ -n "$TITLE" ] || refuse "it has no title"
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git checkout -q -B "$BRANCH" || exit 1
git commit -q -m "$SUBJECT" || exit 1
PUSH_URL="${PUSH_URL:-https://x-access-token:${GH_TOKEN}@github.com/${GITHUB_REPOSITORY}.git}"

if [ "$KIND" = packages ]; then
  # One branch, rebuilt from dev each week, so there is only ever one of these pull requests.
  git push -q --force "$PUSH_URL" "$BRANCH" || exit 1
  if [ "$(gh pr list --repo "$GITHUB_REPOSITORY" --head "$BRANCH" --state open --json number -q length)" != 0 ]; then
    gh pr edit "$BRANCH" --repo "$GITHUB_REPOSITORY" --title "$TITLE" --body-file "$DIR/body.md"
    exit
  fi
  OLD=""
else
  # An open pull request of the same kind for older versions is replaced by this one, and closed once it is open (ID-828).
  OLD="$(gh pr list --repo "$GITHUB_REPOSITORY" --state open --json number,headRefName -q '.[] | "\(.number) \(.headRefName)"' |
    awk -v b="$BRANCH" -v p="bot/$KIND-" '$2 != b && index($2, p) == 1 {print $1}' | tr '\n' ' ')"
  # An earlier run of this may have stopped part way (ID-1294): with the pull request open, only the closing is left; with none
  # open, a branch of this name is what that run left behind, and is replaced.
  OPEN="$(gh pr list --repo "$GITHUB_REPOSITORY" --head "$BRANCH" --state open --json number -q length)" || exit 1
  if [ "$OPEN" = 0 ]; then git push -q --force "$PUSH_URL" "$BRANCH" || exit 1; fi
fi
DRAFT="--draft"
[ "$READY" = true ] && DRAFT=""
if [ "${OPEN:-0}" = 0 ]; then
  gh pr create --repo "$GITHUB_REPOSITORY" --base dev --head "$BRANCH" $DRAFT --title "$TITLE" --body-file "$DIR/body.md" || exit 1
else
  echo "the pull request for $BRANCH is already open, so it is left as it is"
fi
[ -n "$OLD" ] || exit 0
NEW="$(gh pr view "$BRANCH" --repo "$GITHUB_REPOSITORY" --json number -q .number)"
for N in $OLD; do
  gh pr close "$N" --repo "$GITHUB_REPOSITORY" --delete-branch --comment "Replaced by #$NEW, which moves to newer versions."
done
