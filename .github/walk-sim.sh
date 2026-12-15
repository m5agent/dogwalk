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
xcrun simctl boot "$phone" || true
xcodebuild -quiet -project DogWalk.xcodeproj -scheme DogWalk -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath "$RUNNER_TEMP/dw" CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO build > "$RUNNER_TEMP/build.log" 2>&1 || { grep -E 'error:|warning:|BUILD FAILED' "$RUNNER_TEMP/build.log" | cut -c1-340 | tail -70; exit 1; }
echo "iOS build complete"
exit
fi
phone=$(device iOS iPhone)
if [ "$1" = watch ] && [ -z "$(device watchOS Apple)" ]; then xcodebuild -downloadPlatform watchOS | tail -5; fi
watch=$(device watchOS Apple)
app="$RUNNER_TEMP/dw/Build/Products/Debug-iphonesimulator/DogWalk.app"
id=com.yunxuanwu.dogwalk
if [ "$1" = phone ]; then
  xcrun simctl bootstatus "$phone" -b | tail -6
  xcrun simctl install "$phone" "$app"
  xcrun simctl privacy "$phone" grant location "$id" || true
  xcrun simctl status_bar "$phone" override --time 09:41 --batteryState charged --batteryLevel 100 || true
  path=$(xcrun simctl get_app_container "$phone" "$id" data)
  snap() {
    local name="$1"; shift
    echo "Start $name"
    if [[ "$name" == share* ]]; then
      rm -f "$path/Documents/preview.png"
    fi
    xcrun simctl launch --terminate-running-process "$phone" "$id" --store-demo-fixtures "$@" -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
    local shot="observations/$name.png"
    sleep 5
    for take in {1..9}; do
      xcrun simctl io "$phone" screenshot "$shot" >/dev/null
      bytes=$(stat -f%z "$shot")
      if [ "$bytes" -gt 102400 ]; then
        echo "$name populated at $take bytes=$bytes"
        sleep 5
        break
      fi
      sleep 4
    done
    if [[ "$name" == share* ]]; then
      for tick in {1..20}; do
        if [ -s "$path/Documents/preview.png" ]; then
          cp "$path/Documents/preview.png" "observations/$name-card.png"
          mv "$path/Documents/preview.png" "$RUNNER_TEMP/$name.png"
          break
        fi
        sleep 1
      done
    fi
    xcrun simctl io "$phone" screenshot "$shot"
  }
  snap layout --demo-theme=layout --demo-hide-tabs
  snap share-map --demo-screen=shareCard --demo-share-map
  snap share-private --demo-screen=shareCard
  snap import --demo-screen=themeImport
  snap dogs --demo-theme=layout --demo-hide-tabs --demo-screen=openDogs
  snap map --demo-theme=layout --demo-hide-tabs --demo-screen=openFootprints
  snap designer --demo-screen=themeDesigner
  snap home
  xcrun simctl shutdown "$phone"
fi
