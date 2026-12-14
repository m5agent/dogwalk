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
python3 .github/feed-inputs.py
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
  echo "Waiting for iOS"
  xcrun simctl bootstatus "$phone" -b | tail -8
  echo "Installing"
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
xcrun simctl launch --terminate-running-process "$phone" "$id" --exercise-recorder -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
appdata=$(xcrun simctl get_app_container "$phone" "$id" data)
draft="$appdata/Library/Application Support/DogWalkRuntime/active_walk_checkpoint.json"
for tick in {1..45}; do
    if [ -f "$draft" ] && python3 -c 'import json,sys; assert len(json.load(open(sys.argv[1]))["events"])==2' "$draft" 2>/dev/null; then
        echo "Active checkpoint has two events"
        break
    fi
    sleep 2
done
snap active
echo "Three user actions sent"
appdata=$(xcrun simctl get_app_container "$phone" "$id" data)
test -f "$draft"
xcrun simctl terminate "$phone" "$id"
xcrun simctl launch "$phone" "$id"
for tick in {1..30}; do
    if [ ! -f "$draft" ]; then break; fi
    sleep 2
done
snap recovered
xcrun simctl terminate "$phone" "$id"
python3 .github/count_records.py "$appdata" > observations/recovery.json
cat observations/recovery.json
xcrun simctl launch "$phone" "$id"
sleep 5
snap second-reopen
xcrun simctl terminate "$phone" "$id"
python3 .github/count_records.py "$appdata" > observations/second.json
cat observations/second.json
xcrun simctl launch --terminate-running-process "$phone" "$id" --store-demo-fixtures
snap home
xcrun simctl launch --terminate-running-process "$phone" "$id" --store-demo-fixtures --demo-tab=dogs --demo-dog=puppy
snap puppy
xcrun simctl shutdown "$phone" || true
python3 - <<'TEST'
import json
for file in ('recovery','second'):
    rows=json.load(open('observations/'+file+'.json'))
    assert len(rows)==1 and rows[0]==dict(ZDOGENTITY=1,ZWALKENTITY=1,ZWALKEVENTENTITY=2,events_linked_to_walk=2,events_linked_to_dog=2), rows
print("Restored a single walk, one profile and two linked events, unchanged on second launch")
TEST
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
