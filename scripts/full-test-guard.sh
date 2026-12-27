#!/bin/sh
# full-test-guard.sh - ends the Flutter runs of a full test that was stopped part way (ID-1250).
#
#   sh scripts/full-test-guard.sh PID DIR STAMP      started by scripts/full-test.sh, never by hand
#
# Watched on Windows on 2026-12-27: stopping a background full test ends the shell and the children Windows still ties
# to it, and no trap runs. A program Git Bash starts loses that tie, so Flutter went on, writing the log beside the next
# run. This is started the same way, so it outlives the stop too, and ends what is left.
#
# DIR holds one empty file for each Flutter run that is going, named with its process number; full-test.sh takes each
# away when its run ends. So only runs that full-test.sh started are ever ended.
parent=$1
dir=$2
stamp=$3
[ -n "$stamp" ] || exit 2
cd / || exit 2

while kill -0 "$parent" 2> /dev/null; do
  [ -d "$dir" ] || exit 0
  sleep 1
done

# A process and everything below it, children first. Windows and Git Bash each know children the other doesn't: Git Bash
# those it started itself, Windows those below cmd.exe and dart.exe.
# In a subshell of its own at each level, so one call's `pid` is not another's.
end_tree() (
  pid=$1
  for child in $(ps -ef 2> /dev/null | awk -v p="$pid" '$3 == p { print $2 }'); do
    end_tree "$child"
  done
  win=$(cat "/proc/$pid/winpid" 2> /dev/null)
  if [ -n "$win" ]; then
    MSYS_NO_PATHCONV=1 taskkill /T /F /PID "$win" > /dev/null 2>&1
  else
    kill "$pid" 2> /dev/null
  fi
)

for f in "$dir"/*; do
  [ -f "$f" ] || continue
  end_tree "${f##*/}"
  rm -f "$f"
done
rm -f "$stamp"
rmdir "$dir" 2> /dev/null
exit 0
