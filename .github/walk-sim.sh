set -euo pipefail
mkdir -p observations
xcode=$(ls -d /Applications/Xcode_26*.app | sort -V | tail -1)
export DEVELOPER_DIR="$xcode/Contents/Developer"
xcodebuild -version
xcrun simctl list runtimes
printf '%s\n' "using Xcode for mobile targets"
device() {
  xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next((d["udid"] for k,v in sorted(json.load(sys.stdin)["devices"].items(),reverse=True) if sys.argv[1] in k for d in v if sys.argv[2] in d["name"]),""))' "$1" "$2"
}
if [ "$1" = prepare ]; then
  phone=$(device iOS iPhone)
  test -n "$phone"
  xcrun simctl boot "$phone" || true
  exit
fi
if [ "$1" = build ]; then
phone=$(device iOS iPhone)
watch=$(device watchOS Apple)
test -n "$phone"
xcodebuild -quiet -project DogWalk.xcodeproj -scheme DogWalk -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath "$RUNNER_TEMP/dw" CODE_SIGNING_ALLOWED=NO build > "$RUNNER_TEMP/build.log" 2>&1 || { grep -E 'error:|warning:|BUILD FAILED' "$RUNNER_TEMP/build.log" | cut -c1-340 | tail -70; exit 1; }
echo "iOS build complete"
exit
fi
phone=$(device iOS iPhone)
if [ "$1" = watch ] && [ -z "$(device watchOS Apple)" ]; then xcodebuild -downloadPlatform watchOS | tail -5; fi
watch=$(device watchOS Apple)
app="$RUNNER_TEMP/dw/Build/Products/Debug-iphonesimulator/DogWalk.app"
id=com.yunxuanwu.dogwalk
if [ "$1" = phone ]; then
if [ "$1" = phone ]; then
  echo "Waiting for iOS"
  xcrun simctl bootstatus "$phone" -b | tail -8
  echo "Installing"
fi
xcrun simctl install "$phone" "$app"
xcrun simctl privacy "$phone" grant location "$id" || true
echo "Installed"
exit
fi
if [ "$1" = record ]; then
snap() { sleep 5; xcrun simctl io "$phone" screenshot "observations/$1.png"; }
xcrun simctl launch "$phone" "$id" -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
sleep 6
snap first
echo "Initial launch complete"
exit
fi
if [ "$1" = inputs ]; then
snap() { sleep 7; xcrun simctl io "$phone" screenshot "observations/$1.png"; }
xcrun simctl openurl "$phone" dogwalk://start
sleep 5
xcrun simctl openurl "$phone" dogwalk://pee
xcrun simctl openurl "$phone" dogwalk://poop
snap active
echo "Three user actions sent"
appdata=$(xcrun simctl get_app_container "$phone" "$id" data)
if test -f "$appdata/Library/Application Support/active_walk_checkpoint.json"; then echo "active checkpoint present"; fi
xcrun simctl terminate "$phone" "$id"
xcrun simctl launch "$phone" "$id"
snap recovered
xcrun simctl terminate "$phone" "$id"
python3 .github/count_records.py "$appdata" > observations/recovery.json
cat observations/recovery.json
xcrun simctl launch "$phone" "$id"
snap second-reopen
xcrun simctl terminate "$phone" "$id"
python3 .github/count_records.py "$appdata" > observations/second.json
cat observations/second.json
xcrun simctl launch --terminate-running-process "$phone" "$id" --store-demo-fixtures
snap home
xcrun simctl launch --terminate-running-process "$phone" "$id" --store-demo-fixtures --demo-tab=dogs --demo-dog=puppy
snap puppy
xcrun simctl shutdown "$phone" || true
elif [ "$1" = watch ]; then
  test -n "$watch"
  xcrun simctl boot "$watch" || true
  xcrun simctl bootstatus "$watch" -b >/dev/null
  watchapp=$(find "$app/Watch" -maxdepth 1 -name "*.app" | head -1)
  test -n "$watchapp"
  xcrun simctl install "$watch" "$watchapp"
  xcrun simctl launch "$watch" "$id.watchkitapp" --store-demo-watch=active
  sleep 11
  xcrun simctl io "$watch" screenshot observations/watch.png
fi
