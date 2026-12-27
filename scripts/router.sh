#!/bin/sh
# scripts/router.sh - the one way Claude runs a command on the router (ID-1216).
#
#   sh scripts/router.sh run FILE            runs the shell commands in FILE on the router, with /bin/sh
#   sh scripts/router.sh put FILE PATH       copies FILE to PATH on the router, under /tmp or /jffs/cfg-pia-wg, and compares
#
# From Git Bash it goes through WSL, whose key the router knows. The login is read from .claude/testing/router-login,
# which git ignores: a line `ROUTER_LOGIN=name@address`, and `ROUTER_KEY=<path in WSL>` when the key isn't
# ~/.ssh/id_ed25519. Neither is ever written in a tracked file.
#
# Before anything is sent, the commands are checked for what the router's BusyBox lacks (router-rules.sh). A login is
# tried once: the router drops SSH from this PC for a while after a wrong name, so a refused one is noted beside the
# login file, and nothing more is tried until that file is changed. The exit code is the remote command's.
#
# Written after six hand-built commands were refused for using what the router lacks, and the login had changed twice.
set -u
here=$(cd "$(dirname "$0")" && pwd)
. "$here/router-rules.sh"
root=$(cd "$here/.." && pwd)
login_file="${ROUTER_LOGIN_FILE:-$root/.claude/testing/router-login}"
refused="$login_file.refused"

stop() { echo "STOP: $*" >&2; exit 2; }
usage() { echo "usage: sh scripts/router.sh run FILE | put FILE PATH" >&2; exit 2; }

mode="${1:-}"
file="${2:-}"
case "$mode" in run) [ $# -eq 2 ] || usage ;; put) [ $# -eq 3 ] || usage ;; *) usage ;; esac
[ -f "$file" ] || stop "there is no file $file"
[ -f "$login_file" ] || stop "there is no $login_file. Write ROUTER_LOGIN=name@address in it"

login=$(sed -n 's/^ROUTER_LOGIN=//p' "$login_file" | tr -d '\r' | head -1)
key=$(sed -n 's/^ROUTER_KEY=//p' "$login_file" | tr -d '\r' | head -1)
# shellcheck disable=SC2088 # expanded by the shell that runs ssh
[ -n "$key" ] || key='~/.ssh/id_ed25519'
# Both go into a command line, so nothing but what a login and a path are made of is let through.
printf '%s' "$login" | grep -Eq '^[A-Za-z0-9._-]+@[A-Za-z0-9._-]+$' || stop "ROUTER_LOGIN in $login_file is not name@address"
printf '%s' "$key" | grep -Eq '^[A-Za-z0-9._/~-]+$' || stop "ROUTER_KEY in $login_file is not a plain path"
if [ -f "$refused" ] && ! [ "$login_file" -nt "$refused" ]; then
  stop "the router refused this login on $(cat "$refused"), and it is not tried again. Correct $login_file, which is what clears this"
fi

# Runs $1 on the router with this script's stdin as its own.
remote() {
  options="-i $key -o BatchMode=yes -o ConnectTimeout=10"
  err=$(mktemp)
  if command -v wsl.exe >/dev/null 2>&1; then
    MSYS_NO_PATHCONV=1 wsl.exe -e sh -c "ssh $options $login '$1'" 2>"$err"
  else
    # shellcheck disable=SC2086 # one option a word
    eval "ssh $options $login '$1'" 2>"$err"
  fi
  code=$?
  # The notice about post-quantum key exchange comes with every connection, on lines that start with **.
  grep -v '^\*\* ' "$err" >&2
  if [ "$code" -eq 255 ] && grep -q 'Permission denied' "$err"; then
    date '+%Y-%m-%d %H:%M' >"$refused"
    rm -f "$err"
    stop "the router refused the login"
  fi
  rm -f "$err"
  return "$code"
}

if [ "$mode" = run ]; then
  body=$(tr -d '\r' <"$file")
  problem=$(router_problem "$body")
  [ -z "$problem" ] || stop "$problem"
  printf '%s\n' "$body" | remote /bin/sh
  exit $?
fi

path="$3"
case "$path" in *..*) stop "$path has .. in it" ;; /tmp/* | /jffs/cfg-pia-wg/*) ;; *) stop "$path is not under /tmp or /jffs/cfg-pia-wg" ;; esac
printf '%s' "$path" | grep -Eq '^[A-Za-z0-9._/-]+$' || stop "$path is not a plain path"
remote "cat > $path" <"$file" || stop "the copy failed"
there=$(remote "md5sum $path" </dev/null | cut -d' ' -f1)
local_sum=$(md5sum <"$file" | cut -d' ' -f1)
[ -n "$there" ] && [ "$there" = "$local_sum" ] || stop "$path on the router is not the same as $file"
echo "copied and compared: $path"
