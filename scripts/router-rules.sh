#!/bin/sh
# router-rules.sh - what the router's shell doesn't have, in the one place check-bash-rules.sh and router.sh both read
# (ID-855, ID-1216). Sourced by them, never run.
#
# BusyBox on the router has no seq, tee, uniq, logread, timeout or diff and no `command -v`; `sh` there is a memory tool,
# not a shell; and stock's curl refuses a host given as an address (ARCHITECTURE 2, row 7). Each was used again after
# being found once (2026-12-12).

# What is wrong with the router commands in $1, as one sentence, or nothing. A tool name starts a line or follows a
# space, an operator, a bracket, a quote or a backtick.
router_problem() {
  if printf '%s' "$1" | grep -Eq '(^|[][:space:];|&(`"'"'"'])sh[[:space:]]'; then
    echo "Router (ID-855): run /bin/sh, never sh: on the router sh is a memory tool, not a shell."
    return
  fi
  bad=$(printf '%s' "$1" | grep -Eo '(^|[][:space:];|&(`"'"'"'])(seq|tee|uniq|logread|timeout|diff)([[:space:]]|$)' | head -1 |
    grep -Eo 'seq|tee|uniq|logread|timeout|diff')
  if [ -n "$bad" ]; then
    echo "Router (ID-855): BusyBox on the router has no $bad. Use a while loop for seq, '> file; cat file' for tee, awk for uniq and diff (or cmp), /tmp/syslog.log for logread, and a background job with kill for timeout."
    return
  fi
  if printf '%s' "$1" | grep -Eq 'command[[:space:]]+-v'; then
    echo "Router (ID-855): the router's shell has no 'command -v'; test the path with [ -x /path ] instead."
    return
  fi
  if printf '%s' "$1" | grep -Eq 'curl[^;&|]*https?://[0-9]{1,3}(\.[0-9]{1,3}){3}'; then
    echo "Router (ID-855): stock's curl refuses a host given as an address (ARCHITECTURE 2, row 7). Use the hostname with --resolve host:443:address."
  fi
}
