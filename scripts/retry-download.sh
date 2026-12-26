#!/bin/sh
# retry-download.sh - runs a build, and runs it once more when it failed because a download did (ID-1152).
#
#   sh scripts/retry-download.sh flutter build appbundle --release
#
# Five pull request runs between 2026-11-29 and 2026-12-22 failed at "Build release bundle" and passed when re-run by hand;
# the three logs still readable said Gradle could not resolve a library. A failure that says anything else is not retried:
# it ends the step at once with the build's own status. RETRY_WAIT is the seconds between the two tries (60).
[ $# -gt 0 ] || { echo "usage: retry-download.sh COMMAND..." >&2; exit 2; }
DOWNLOAD_ERRORS='Could not resolve|Could not GET|Could not download|Could not HEAD|disabled due to earlier error|status code (429|5[0-9][0-9])|Connection reset|Read timed out'

log=$(mktemp) || exit 2
trap 'rm -f "$log" "$log.status"' EXIT

run() {
  { "$@" 2>&1; echo $? >"$log.status"; } | tee "$log"
  return "$(cat "$log.status")"
}

run "$@"
status=$?
[ "$status" -ne 0 ] || exit 0
grep -Eq "$DOWNLOAD_ERRORS" "$log" || exit "$status"
echo "retry-download.sh: the failure was a download, so trying once more in ${RETRY_WAIT:-60} s."
sleep "${RETRY_WAIT:-60}"
run "$@"
exit $?
