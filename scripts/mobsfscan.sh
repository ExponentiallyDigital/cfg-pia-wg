#!/bin/sh
# mobsfscan.sh - runs the MobSF job's scan the way CI runs it (ID-1029).
#
# Run it from the repository's root, in WSL or Linux: sh scripts/mobsfscan.sh
# From Windows: wsl.exe sh scripts/mobsfscan.sh
#
# It runs on Linux only. On Windows mobsfscan silently skips its semgrep rules, so a run there reports protections as
# missing that it never looked for, and none of the faults those rules find.
#
# MOBSFSCAN_HOME is the folder holding the install, ~/.venvs/mobsfscan by default (BUILDING.md says how it is made).
set -e
if [ "$(uname -s)" != "Linux" ]; then
  echo "mobsfscan.sh: run this in WSL or Linux; on Windows mobsfscan skips its semgrep rules." >&2
  exit 1
fi
# The version the CI action is pinned to; test/unit/security_workflows_test.dart holds the two together.
version=1.2.0
home=${MOBSFSCAN_HOME:-$HOME/.venvs/mobsfscan}
if [ ! -x "$home/bin/mobsfscan" ]; then
  echo "mobsfscan.sh: mobsfscan is not installed in $home. See BUILDING.md, the security scans." >&2
  exit 1
fi
installed=$("$home/bin/python" -c 'from importlib.metadata import version; print(version("mobsfscan"))')
if [ "$installed" != "$version" ]; then
  echo "mobsfscan.sh: $home holds mobsfscan $installed and CI runs $version. See BUILDING.md." >&2
  exit 1
fi
PATH="$home/bin:$PATH" exec "$home/bin/mobsfscan" android ios --config .mobsf "$@"
