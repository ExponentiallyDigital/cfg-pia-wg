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
flutter pub get > pub.log 2>&1 || fail "flutter pub get" pub.log
dart run tool/launcher_icons.dart > icons.log 2>&1 || fail "launcher icons" icons.log

udid=$(xcrun simctl list devices available | grep -E '^ +iPhone [0-9]+' | tail -1 | grep -oE '[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}')
[ -n "$udid" ] || fail "no iPhone simulator is available"

if [ -n "$sim" ]; then
  # Signed, never --no-codesign: an unsigned app can't use the password store or share with its widget.
  flutter build ios --simulator --debug > build.log 2>&1 || fail "the signed Simulator build" build.log
  app=build/ios/iphonesimulator/Runner.app
  xcrun simctl boot "$udid" > /dev/null 2>&1
  xcrun simctl bootstatus "$udid" > /dev/null 2>&1
  xcrun simctl install "$udid" "$app" || fail "installing on the Simulator"
  id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist") || fail "reading the app's identifier"
  pid=$(xcrun simctl launch "$udid" "$id" | awk '{print $2}')
  [ -n "$pid" ] || fail "launching on the Simulator"
  sleep 20
  kill -0 "$pid" 2> /dev/null || fail "the app did not stay up on the Simulator"
  xcrun simctl terminate "$udid" "$id" > /dev/null 2>&1
  echo "IOS-SIMULATOR-PASSED $id"
fi

xcodebuild test -workspace ios/Runner.xcworkspace -scheme Runner -destination "id=$udid" \
  -only-testing:RunnerTests -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO > xcodebuild-test.log 2>&1 ||
  fail "xcodebuild test" xcodebuild-test.log
# A run that compiled no tests also "succeeds", so count them, as quality_and_security.yml does.
passed=$(grep -ciE "test case .*passed" xcodebuild-test.log)
[ "$passed" -ge 4 ] || fail "expected 4 iPhone tests to pass, saw $passed" xcodebuild-test.log
echo "IOS-TESTS-PASSED $passed tests"
