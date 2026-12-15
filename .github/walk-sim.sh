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
  xcrun simctl status_bar "$phone" override --time 09:41 --batteryState charged --batteryLevel 100 || true
  snap() {
    local name="$1"; shift
    echo "Start $name"
    xcrun simctl launch --terminate-running-process "$phone" "$id" --store-demo-fixtures "$@" -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
    sleep 12
    local shot="observations/$name.png"
    for take in 1 2 3 4 5 6; do
      xcrun simctl io "$phone" screenshot "$shot" >/dev/null
      bytes=$(stat -f%z "$shot")
      if [ "$bytes" -gt 102400 ]; then
        echo "$name first populated frame $take bytes=$bytes"
        cp "$shot" "$RUNNER_TEMP/first.png"
        sleep 8
        xcrun simctl io "$phone" screenshot "$shot"
        if [ "$(stat -f%z "$shot")" -lt 102400 ]; then cp "$RUNNER_TEMP/first.png" "$shot"; fi
        return
      fi
      echo "$name frame $take bytes=$bytes still waiting"
      sleep 6
    done
  }
  snap home
  snap dogs --demo-tab=dogs --demo-dog=puppy
  snap footprints --demo-tab=footprints
  snap theme --demo-screen=themeDesigner
  snap import --demo-screen=themeImport
  snap settings --demo-tab=settings
  snap stats --demo-screen=stats
  snap active --demo-screen=activeWalk
  xcrun simctl shutdown "$phone"
fi
