#!/bin/sh
# emulator-lib.sh - reads and drives the app on the Android emulator as text, for hand tests Claude runs (ID-857).
#
# Source it from Git Bash: . scripts/emulator-lib.sh
# Needs adb on the PATH. EMU picks the device (emulator-5554 by default) and UI the file a dump goes to.
#
# Why it exists: on 2026-12-12 three runs of TESTING.md's BRK-12 failed on how the screen was read: a tap that missed
# NETWORK, a screen read before it had changed, and REFRESH, which has no label while its lookup runs, waited for with
# a fixed sleep. The fourth run, rehearsed untimed and waiting for REFRESH to come back, passed. So: wait for a label,
# never a fixed time; tap a label, never coordinates; and rehearse a timed run untimed first (CONTEXT.md section 1).
# The screen is read as text, never as a picture (CONTEXT.md section 1): Flutter puts its text in content-desc.

EMU="${EMU:-emulator-5554}"
PKG="${PKG:-com.exponentiallydigital.pia_wireguard_cfga}"
UI="${UI:-${TMPDIR:-/tmp}/emulator-ui.xml}"

emu() { adb -s "$EMU" "$@"; }

# Reads the screen into $UI.
dump() {
  emu shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1
  emu shell cat /sdcard/ui.xml > "$UI" 2> /dev/null
}

# Every text and content-desc in the last dump, one a line.
# The note goes to stderr, so the list can still be piped (ID-1004: a line it left out was reported as missing).
texts() {
  echo 'note: a line not listed here may still be on the screen; ask, or read it another way, before saying it is missing' >&2
  grep -o 'text="[^"]*"\|content-desc="[^"]*"' "$UI" | grep -v '=""'
}

# Whether the last dump has $1 anywhere in it.
has() { grep -q "$1" "$UI"; }

# The centre, "x y", of the first node whose text or content-desc is exactly $1; status 1 when there is none.
center_of() {
  b=$(tr '>' '\n' < "$UI" | grep -F -e "content-desc=\"$1\"" -e "text=\"$1\"" | head -1 | grep -o 'bounds="[^"]*"' | grep -o '[0-9][0-9]*' | tr '\n' ' ')
  # shellcheck disable=SC2086 # split into words on purpose
  set -- $b
  [ $# -eq 4 ] || return 1
  echo "$((($1 + $3) / 2)) $((($2 + $4) / 2))"
}

# Taps the node labelled exactly $1 in the last dump; says so and returns 1 when it isn't there.
tap() {
  xy=$(center_of "$1") || {
    echo "!! no \"$1\" on screen" >&2
    return 1
  }
  # shellcheck disable=SC2086 # split into words on purpose
  emu shell input tap $xy
}

# Dumps every 2 seconds until a node labelled exactly $1 shows, for up to $2 seconds (60); 1 when it never does.
wait_for() {
  waited=0
  while [ "$waited" -lt "${2:-60}" ]; do
    dump
    center_of "$1" > /dev/null && return 0
    sleep 2
    waited=$((waited + 2))
  done
  echo "!! \"$1\" not seen in ${2:-60} s" >&2
  return 1
}

# Opens the app and goes HOME until the menu shows (APP LOG and SETTINGS both on screen).
menu() {
  emu shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1
  i=0
  while [ "$i" -lt 4 ]; do
    wait_for 'APP LOG' 6 2> /dev/null && has 'content-desc="SETTINGS"' && return 0
    tap HOME 2> /dev/null || emu shell input keyevent 4
    i=$((i + 1))
  done
  echo "!! the menu was not reached" >&2
  return 1
}
