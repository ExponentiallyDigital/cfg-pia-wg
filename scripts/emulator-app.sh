#!/bin/sh
# emulator-app.sh - builds the debug app with the store key and installs it on the emulator (ID-1127).
#
#   sh scripts/emulator-app.sh
#
# Without the key a debug build has everything unlocked and can't show the purchase. On 2026-12-24 Andrew was asked to
# install and log in for a purchase check before anyone had checked the build carried a key. So: no key, no build. The
# key is read from secrets/revenuecat_android_key, which git ignores, and is never printed. EMU picks the device
# (emulator-5554 by default). Installing restarts the app, so it is logged out of the router afterwards.

root=$(git rev-parse --show-toplevel 2> /dev/null) || exit 2
cd "$root" || exit 2
keyfile=secrets/revenuecat_android_key

key=
[ -f "$keyfile" ] && key=$(tr -d ' \t\r\n' < "$keyfile")
if [ -z "$key" ]; then
  echo "emulator-app.sh: $keyfile is missing or empty, so nothing was built or installed." >&2
  exit 1
fi

EMU="${EMU:-emulator-5554}"
command -v adb > /dev/null 2>&1 || PATH="$LOCALAPPDATA/Android/Sdk/platform-tools:$PATH"
log=$(mktemp) || exit 2
trap 'rm -f "$log"' EXIT

if ! flutter build apk --debug "--dart-define=REVENUECAT_ANDROID_KEY=$key" > "$log" 2>&1; then
  grep -v -F "$key" "$log" | tail -20
  echo "emulator-app.sh: the build failed, so nothing was installed." >&2
  exit 1
fi
if ! adb -s "$EMU" install -r build/app/outputs/flutter-apk/app-debug.apk > "$log" 2>&1; then
  tail -10 "$log"
  echo "emulator-app.sh: the build could not be installed on $EMU." >&2
  exit 1
fi
echo "emulator-app.sh: installed on $EMU, built with the store key."
