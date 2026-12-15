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
  xcrun simctl boot "$phone" || true
  xcrun simctl bootstatus "$phone" -b | tail -6
  xcrun simctl install "$phone" "$app"
  xcrun simctl privacy "$phone" grant location "$id" || true
  snap() {
    local name="$1"; shift
    echo "Capture $name"
    xcrun simctl launch --terminate-running-process "$phone" "$id" --store-demo-fixtures -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN "$@"
    sleep 10
    xcrun simctl io "$phone" screenshot "observations/$name.png"
  }
  snap settings --demo-tab=settings
  snap home
  snap dogs --demo-tab=dogs
  snap footprints --demo-tab=footprints
  snap settings-return --demo-tab=settings
  snap theme --demo-screen=themeDesigner
  snap import --demo-screen=themeImport
  snap matcha --demo-theme=matcha --demo-tab=settings
  xcrun simctl ui "$phone" appearance dark
  snap dark --demo-tab=settings
  snap dark-home
  xcrun simctl shutdown "$phone"
elif [ "$1" = watch ]; then
  test -n "$watch"
  xcrun simctl boot "$watch" || true
  xcrun simctl bootstatus "$watch" -b | tail -6
  watchapp=$(find "$app/Watch" -maxdepth 1 -name "*.app" | head -1)
  test -n "$watchapp"
  xcrun simctl install "$watch" "$watchapp"
  for shot in status details controls active; do
    args="--store-demo-watch=$shot"
    if [ "$shot" = details ]; then args="--store-demo-watch=status --demo-watch-details"; fi
    xcrun simctl launch --terminate-running-process "$watch" "$id.watchkitapp" $args
    sleep 12
    xcrun simctl io "$watch" screenshot "observations/watch-$shot.png"
  done
fi
