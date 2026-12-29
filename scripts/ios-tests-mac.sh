#!/bin/sh
# ios-tests-mac.sh - the half of scripts/ios-tests.sh that runs on the Mac, from the copy it was sent in (ID-1106).
# The copy is removed when it ends. Prints IOS-SIMULATOR-PASSED and IOS-TESTS-PASSED, which the other half reads.
sim="$1"
tree="$HOME/cfg-ios-test"
cd "$tree" || exit 1
trap 'cd "$HOME" && rm -rf "$tree"' EXIT

fail() {
  echo "FAILED: $1"
  [ -z "$2" ] || tail -30 "$2"
  exit 1
}

# A git repository, so the build can read a commit as it does in a checkout.
git init -q . && git add -A > /dev/null 2>&1 && git -c user.name=ios -c user.email=ios@example.invalid commit -qm ios
# The Flutter the project names and the packages it locked, since this is the check of an update to either (ID-1251).
want=$(sed -n 's/^  flutter: \([0-9.]*\).*/\1/p' pubspec.yaml | head -1)
have=$(flutter --version 2> /dev/null | sed -n 's/^Flutter \([0-9.]*\).*/\1/p')
[ "$have" = "$want" ] || fail "the Mac has Flutter ${have:-unknown} and pubspec.yaml names $want: run flutter upgrade or flutter downgrade there first"
flutter pub get --enforce-lockfile > pub.log 2>&1 || fail "flutter pub get" pub.log

udid=$(xcrun simctl list devices available | grep -E '^ +iPhone [0-9]+' | tail -1 | grep -oE '[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}')
[ -n "$udid" ] || fail "no iPhone simulator is available"

sh scripts/ios-sim-tests.sh "$udid" > sim-tests.log 2>&1 || fail "the iPhone tests" sim-tests.log
cat sim-tests.log

# ABOUT's build details, written into the built app by ios/stamp_build_info.sh (ID-395). A key that isn't there would only
# show as "unknown" on an iPhone, and GitHub's simulator check, which read them back, is gone (ID-1251).
products=$(xcodebuild -showBuildSettings -workspace ios/Runner.xcworkspace -scheme Runner -destination "id=$udid" 2> /dev/null |
  sed -n 's/^ *BUILT_PRODUCTS_DIR = //p' | head -1)
plist="$products/Runner.app/Info.plist"
[ -f "$plist" ] || fail "no built app to read the build details from ($plist)"
for key in CfgGitCommit CfgGitCommitDate CfgGitBranch CfgRunnerId CfgBuildTimestamp CfgBuildType DTPlatformVersion DTXcode; do
  value=$(plutil -extract "$key" raw "$plist" 2> /dev/null) || fail "$key is missing from the built app"
  echo "$key = $value"
done
[ "$(plutil -extract CfgGitCommit raw "$plist")" = "$(git log -1 --abbrev=7 --format=%h)" ] || fail "the built app's commit is not this one"

passed=$(sed -n 's/^Tests passed: //p' sim-tests.log)
echo "IOS-TESTS-PASSED $passed tests"

# Last, because running the tests puts their own build, which isn't signed, over whatever is on the Simulator. Until ID-1314 this
# came first, and on 2026-12-29 the app Andrew was asked to try couldn't save a widget key.
if [ -n "$sim" ]; then
  # Signed, never --no-codesign: an unsigned app can't use the password store or share with its widget.
  flutter build ios --simulator --debug > build.log 2>&1 || fail "the signed Simulator build" build.log
  app=build/ios/iphonesimulator/Runner.app
  xcrun simctl boot "$udid" > /dev/null 2>&1
  xcrun simctl bootstatus "$udid" > /dev/null 2>&1
  xcrun simctl install "$udid" "$app" || fail "installing on the Simulator"
  id=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist") || fail "reading the app's identifier"
  # What is on the Simulator, not what was built. A Simulator app carries its entitlements in the program itself, and the
  # Keychain goes by application-identifier: read on 2026-12-29, the signed app had it and the tests' build did not.
  installed=$(xcrun simctl get_app_container "$udid" "$id" app) || fail "finding the app on the Simulator"
  grep -aq 'application-identifier' "$installed/Runner" || fail "the app on the Simulator is not signed: it has no application-identifier entitlement"
  pid=$(xcrun simctl launch "$udid" "$id" | awk '{print $2}')
  [ -n "$pid" ] || fail "launching on the Simulator"
  sleep "${LAUNCH_WAIT:-20}"
  kill -0 "$pid" 2> /dev/null || fail "the app did not stay up on the Simulator"
  # Left open, for Andrew to try.
  echo "IOS-SIMULATOR-PASSED $id"
fi
