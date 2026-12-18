#!/bin/sh
# check-sonar-rules.sh - fails when SonarCloud's Dart profile and scripts/sonar-dart-rules.json differ (ID-903).
#
# The map names what catches each rule in the profile before a push: a lint in analysis_options.yaml, an analyzer
# diagnostic, a test, or a written reason. test/unit/sonar_rules_test.dart keeps the map true; this keeps it complete.
# SonarCloud adds rules to a profile without telling anyone, and the first sign used to be a pull request with an issue
# on it (build 612, dart:S7112, which cost a build). Run weekly by .github/workflows/weekly_updates.yml, and by hand:
#
#   sh scripts/check-sonar-rules.sh
#
# Reads SonarCloud's public API, no token. Exit 0: the two agree. Exit 1: they differ, and the rules are listed.
# Exit 2: SonarCloud could not be read, which says nothing about the rules.
org="exponentiallydigital"
project="ExponentiallyDigital_cfg-pia-wg"
api="https://sonarcloud.io/api"

command -v jq >/dev/null 2>&1 || { echo "check-sonar-rules: jq is needed" >&2; exit 2; }
root=$(git rev-parse --show-toplevel 2>/dev/null) || root=$(dirname "$0")/..
map="$root/scripts/sonar-dart-rules.json"
[ -f "$map" ] || { echo "check-sonar-rules: $map is missing" >&2; exit 2; }

profile=$(curl -sf "$api/qualityprofiles/search?organization=$org&project=$project&language=dart" | jq -r '.profiles[0].key // empty')
[ -n "$profile" ] || { echo "check-sonar-rules: SonarCloud's Dart profile for $project could not be read" >&2; exit 2; }

live=$(curl -sf "$api/rules/search?organization=$org&qprofile=$profile&activation=true&ps=500" | jq -r '.rules[].key // empty' | tr -d '\r' | sed 's/^dart://' | LC_ALL=C sort)
[ -n "$live" ] || { echo "check-sonar-rules: SonarCloud's rule list for the profile could not be read" >&2; exit 2; }
mine=$(jq -r '.rules | keys[]' "$map" | tr -d '\r' | LC_ALL=C sort)

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf '%s\n' "$live" >"$tmp/live"
printf '%s\n' "$mine" >"$tmp/mine"
added=$(LC_ALL=C comm -23 "$tmp/live" "$tmp/mine")
removed=$(LC_ALL=C comm -13 "$tmp/live" "$tmp/mine")

if [ -z "$added" ] && [ -z "$removed" ]; then
  echo "check-sonar-rules: ok, the map and SonarCloud's profile agree on $(printf '%s\n' "$live" | wc -l | tr -d ' ') rules"
  exit 0
fi
[ -z "$added" ] || printf 'In SonarCloud'"'"'s profile and not in the map (add each, naming the lint or test that catches it):\n%s\n' "$added"
[ -z "$removed" ] || printf 'In the map and no longer in SonarCloud'"'"'s profile (remove each):\n%s\n' "$removed"
exit 1
