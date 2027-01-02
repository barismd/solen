#!/usr/bin/env bash
# Builds the interface on a Mac. The interface to the engine comes out of the engine patches.
#   ui/build.sh OUT        SolenUI.framework for the app
#   ui/build.sh OUT demo   the interface alone as an app for simulators, with pictures of its screens
#   ui/build.sh OUT tests  tests that touch the interface on simulators, with pictures of each step (needs xcodegen)
set -euo pipefail
LOW=16.0  # The oldest iOS the interface runs on, see Sources/Older.swift. ui/demo/project.yml has it too.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; WORK="$(mktemp -d)"
( cd "$WORK" && git init -q . && grep -l '^+++ b/.*/solen_ui_api\.h' "$ROOT"/engine/patches/src/*.patch | while read -r patch; do git apply --include='*/solen_ui_api.h' "$patch"; done )
compile() { xcrun --sdk "$1" swiftc -O -swift-version 5 -parse-as-library -target "$2" -import-objc-header "$WORK/content/shell/browser/solen_ui_api.h" "${@:3}" "$ROOT"/ui/Sources/*.swift; }
words() { for l in "$ROOT"/ui/*.lproj; do mkdir -p "$1/${l##*/}"; plutil -convert binary1 -o "$1/${l##*/}/Localizable.strings" "$l/Localizable.strings"; done; }
framework() {
  local out="$1/SolenUI.framework"; words "$out"; cp -R "$ROOT/ui/Fonts" "$out/"
  compile iphoneos "arm64-apple-ios$LOW" -module-name SolenUI -emit-library -o "$out/SolenUI" -Xlinker -install_name -Xlinker @rpath/SolenUI.framework/SolenUI
  # The app's icon, light, dark and tinted. app/package.py puts it into the app.
  mkdir -p "$1/Icon"
  xcrun actool "$ROOT/brand/Assets.xcassets" --compile "$1/Icon" --platform iphoneos --minimum-deployment-target $LOW --target-device iphone --target-device ipad --app-icon AppIcon --output-partial-info-plist "$1/Icon/Icon.plist"
  ls -l "$out" "$1/Icon"
}
demo() {
  local app="$WORK/Demo.app" id device scene side; words "$app"; mkdir -p "$1"
  compile iphonesimulator "arm64-apple-ios$LOW-simulator" -module-name Demo -emit-executable -o "$app/Demo" "$ROOT"/ui/demo/{Demo,WebKitTab}.swift
  plutil -convert binary1 -o "$app/Info.plist" "$ROOT/ui/demo/Info.plist"
  xcrun simctl list devices available | grep -E 'iPhone|iPad'
  for device in iPhone iPad; do
    id="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"]; w={"iPhone":["iPhone 17","iPhone 16"],"iPad":["iPad (A16)","iPad Air 11"]}[sys.argv[1]]; a=[x for k in sorted(d, reverse=True) if "iOS" in k for x in d[k]]; print(next((x["udid"] for n in w for x in a if x["name"].startswith(n)), next(x["udid"] for x in a if sys.argv[1] in x["name"])))' $device)"
    xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" > /dev/null
    xcrun simctl ui "$id" appearance "${DEMO_LOOK:-light}"; xcrun simctl status_bar "$id" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 || true
    xcrun simctl spawn "$id" defaults write -g AppleLanguages -array "${DEMO_LANGUAGE:-tr}"
    xcrun simctl install "$id" "$app"
    open -a Simulator --args -CurrentDeviceUDID "$id" || true; sleep 5
    for side in 0 1; do
      # An iPad app cannot turn the screen itself.
      [ $side$device = 1iPad ] && { osascript -e 'tell application "Simulator" to activate' -e 'delay 1' -e 'tell application "System Events" to key code 123 using command down' || true; sleep 4; }
      for scene in ${DEMO_SCENES:-start page reader site downloads failure tabs groups edit private bookmarks reading settings welcome fast extensions popup install menu extensionmenu clear small}; do
      SIMCTL_CHILD_SCENE=$scene SIMCTL_CHILD_PAGE="${DEMO_PAGE:-}" SIMCTL_CHILD_SOLEN_FAST_MODE=off SIMCTL_CHILD_LANDSCAPE=$([ $device = iPhone ] && echo $side || echo 0) xcrun simctl launch --terminate-running-process "$id" com.solen.demo -AppleLanguages "(${DEMO_LANGUAGE:-tr})" -SolenFastMode none $([ $scene = welcome ] || echo "-SolenWelcomed YES") > /dev/null
      sleep $([ $scene = tabs ] && echo 40 || echo 16)
      xcrun simctl io "$id" screenshot --type=png "$1/$device-$([ $side = 1 ] && echo landscape || echo portrait)-$scene.png" 2> /dev/null
    done; done
    xcrun simctl shutdown "$id"
  done
  find "$HOME/Library/Logs/DiagnosticReports" -name 'Demo*' -exec cp {} "$1/" \; 2> /dev/null || true
  ls -l "$1"
}
tests() {
  local device name id version bad=0; mkdir -p "$1"
  cp -R "$ROOT/ui/Sources" "$ROOT/ui/demo" "$WORK/"; cp "$ROOT/ui/demo/project.yml" "$ROOT/ui/demo/Info.plist" "$WORK/content/shell/browser/solen_ui_api.h" "$WORK/"
  ( cd "$WORK" && xcodegen generate --quiet && xcodebuild build-for-testing -project Demo.xcodeproj -scheme Demo -destination 'generic/platform=iOS Simulator' -derivedDataPath build -quiet )
  for device in ${TEST_DEVICES:-iPhone iPad}; do
    # The first start of a simulator takes minutes, and a test that waits for it hangs.
    name="${device%@*}"; version="${device#"$name"}"; version="${version#@}"
    case $name in iPhone) name='iPhone 17';; iPad) name='iPad (A16)';; *) name="${name//_/ }";; esac
    if [ -n "$version" ]; then
      # An older iOS: iPhone_14@16.4. Apple offers the system itself.
      xcrun simctl list runtimes | grep -q "^iOS $version" || xcodebuild -downloadPlatform iOS -buildVersion "$version" | tail -1
      id="$(xcrun simctl create "$name $version" "$name" "$(xcrun simctl list runtimes -j | python3 -c 'import json,sys; print(next((x["identifier"] for x in json.load(sys.stdin)["runtimes"] if x["platform"] == "iOS" and x["version"].startswith(sys.argv[1])), "none"))' "$version")")" || id=""
    else
      id="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next((x["udid"] for a in json.load(sys.stdin)["devices"].values() for x in a if x["name"] == sys.argv[1]), ""))' "$name")"
      [ -n "$id" ] || id="$(xcrun simctl create "$name" "$name")" || id=""
    fi
    [ -n "$id" ] || { ls -d /Applications/Xcode*; xcrun simctl list runtimes; xcrun simctl list devicetypes | grep -E 'iPhone|iPad'; return 1; }
    xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" > /dev/null
    # A new simulator is busy with itself for minutes after that, an old iOS so much that no test can begin.
    for _ in $(seq 60); do [ "$(sysctl -n vm.loadavg | awk '{print ($2 < n)}' n="$(sysctl -n hw.ncpu)")" = 1 ] && break; sleep 10; done
    TEST_RUNNER_PICTURES="$1" xcodebuild test-without-building -project "$WORK/Demo.xcodeproj" -scheme Demo -derivedDataPath "$WORK/build" ${TESTS:+$(printf -- '-only-testing:Tests/Tests/%s ' $TESTS)} \
      -destination "id=$id" -test-timeouts-enabled YES -default-test-execution-time-allowance 600 > "$1/$device.log" 2>&1 || bad=1
    grep -E "^Test Case .*(passed|failed)|error: |Executed" "$1/$device.log" | sort -u
    xcrun simctl shutdown "$id"
  done
  find "$HOME/Library/Logs/DiagnosticReports" -name 'Demo*' -exec cp {} "$1/" \; 2> /dev/null || true
  return $bad
}
case "${2:-}" in demo) demo "$1";; tests) tests "$1";; *) framework "$1";; esac
