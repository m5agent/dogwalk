set -euo pipefail
mkdir observations
xcode=$(ls -d /Applications/Xcode_26*.app | sort -V | tail -1)
export DEVELOPER_DIR="$xcode/Contents/Developer"
xcodebuild -version
xcrun simctl list runtimes
device() {
  xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next((d["udid"] for k,v in sorted(json.load(sys.stdin)["devices"].items(),reverse=True) if sys.argv[1] in k for d in v if sys.argv[2] in d["name"]),""))' "$1" "$2"
}
if [ -z "$(device watchOS Apple)" ]; then xcodebuild -downloadPlatform watchOS | tail -5; fi
phone=$(device iOS iPhone)
watch=$(device watchOS Apple)
test -n "$phone"
xcodebuild -quiet -project DogWalk.xcodeproj -scheme DogWalk -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath "$RUNNER_TEMP/dw" CODE_SIGNING_ALLOWED=NO build > "$RUNNER_TEMP/build.log" 2>&1 || { grep -E 'error:|warning:|BUILD FAILED' "$RUNNER_TEMP/build.log" | cut -c1-340 | tail -70; exit 1; }
echo "iOS build complete"
app="$RUNNER_TEMP/dw/Build/Products/Debug-iphonesimulator/DogWalk.app"
id=com.yunxuanwu.dogwalk
xcrun simctl boot "$phone"
xcrun simctl bootstatus "$phone" -b >/dev/null
xcrun simctl install "$phone" "$app"
xcrun simctl privacy "$phone" grant location "$id"
snap() { sleep 5; xcrun simctl io "$phone" screenshot "observations/$1.png"; }
xcrun simctl launch "$phone" "$id" -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
snap first
xcrun simctl openurl "$phone" dogwalk://start
sleep 2
xcrun simctl openurl "$phone" dogwalk://pee
xcrun simctl openurl "$phone" dogwalk://poop
snap active
xcrun simctl terminate "$phone" "$id"
xcrun simctl launch "$phone" "$id"
snap recovered
xcrun simctl launch --terminate-running-process "$phone" "$id" --store-demo-fixtures
snap home
xcrun simctl launch --terminate-running-process "$phone" "$id" --store-demo-fixtures --demo-tab=dogs --demo-dog=puppy
snap puppy
if [ -n "$watch" ]; then
  xcrun simctl boot "$watch"
  xcrun simctl bootstatus "$watch" -b >/dev/null
  xcrun simctl install "$watch" "$app/Watch/DogWalkWatch.app"
  xcrun simctl launch "$watch" "$id.watchkitapp" --store-demo-watch=active
  sleep 6
  xcrun simctl io "$watch" screenshot observations/watch.png
fi
