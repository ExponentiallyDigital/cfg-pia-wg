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
# newlines. -1 when the block has no fence. A character is a byte that is not a UTF-8 continuation byte.
play_fence_chars() {
  block=$(cat)
  if ! printf '%s\n' "$block" | grep -q '^```play'; then echo -1; return; fi
  fence=$(printf '%s\n' "$block" | awk '/^```play[ \t]*$/ { f = 1; next } /^```[ \t]*$/ { if (f) exit } f')
  bytes=$(printf '%s' "$fence" | wc -c | tr -d ' ')
  cont=$(printf '%s' "$fence" | LC_ALL=C tr -cd '\200-\277' | wc -c | tr -d ' ')
  echo $((bytes - cont))
}

# The highest version tag.
previous_tag() { git tag --list 'v*' --sort=-v:refname | head -n 1; }

# Succeeds when a store screenshot differs between tag $1 and ref $2.
pictures_changed() {
  [ -n "$(git diff --name-only "$1" "$2" -- play-store/screenshots app-store/screenshots 2>/dev/null)" ]
}
