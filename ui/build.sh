#!/usr/bin/env bash
# Builds the interface on a Mac. The interface to the engine comes out of the engine patches.
#   ui/build.sh OUT        SolenUI.framework for the app
#   ui/build.sh OUT demo   the interface alone as an app for simulators, with pictures of its screens
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; WORK="$(mktemp -d)"
( cd "$WORK" && git init -q . && grep -l '^+++ b/.*/solen_ui_api\.h' "$ROOT"/engine/patches/src/*.patch | while read -r patch; do git apply --include='*/solen_ui_api.h' "$patch"; done )
compile() { xcrun --sdk "$1" swiftc -O -swift-version 5 -parse-as-library -target "$2" -import-objc-header "$WORK/content/shell/browser/solen_ui_api.h" "${@:3}" "$ROOT"/ui/Sources/*.swift; }
words() { mkdir -p "$1/tr.lproj"; plutil -convert binary1 -o "$1/tr.lproj/Localizable.strings" "$ROOT/ui/tr.lproj/Localizable.strings"; }
framework() {
  local out="$1/SolenUI.framework"; words "$out"
  compile iphoneos arm64-apple-ios26.0 -module-name SolenUI -emit-library -o "$out/SolenUI" -Xlinker -install_name -Xlinker @rpath/SolenUI.framework/SolenUI
  # The app's icon, light, dark and tinted. app/package.py puts it into the app.
  mkdir -p "$1/Icon"
  xcrun actool "$ROOT/brand/Assets.xcassets" --compile "$1/Icon" --platform iphoneos --minimum-deployment-target 26.0 --target-device iphone --target-device ipad --app-icon AppIcon --output-partial-info-plist "$1/Icon/Icon.plist"
  ls -l "$out" "$1/Icon"
}
demo() {
  local app="$WORK/Demo.app" id device scene side; words "$app"; mkdir -p "$1"
  compile iphonesimulator arm64-apple-ios26.0-simulator -module-name Demo -emit-executable -o "$app/Demo" "$ROOT/ui/demo/Demo.swift"
  plutil -convert binary1 -o "$app/Info.plist" "$ROOT/ui/demo/Info.plist"
  xcrun simctl list devices available | grep -E 'iPhone|iPad'
  for device in iPhone iPad; do
    id="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"]; w={"iPhone":["iPhone 17","iPhone 16"],"iPad":["iPad (A16)","iPad Air 11"]}[sys.argv[1]]; a=[x for k in sorted(d, reverse=True) if "iOS" in k for x in d[k]]; print(next((x["udid"] for n in w for x in a if x["name"].startswith(n)), next(x["udid"] for x in a if sys.argv[1] in x["name"])))' $device)"
    xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" > /dev/null
    xcrun simctl spawn "$id" defaults write -g AppleLanguages -array "${DEMO_LANGUAGE:-tr}"
    xcrun simctl install "$id" "$app"
    open -a Simulator --args -CurrentDeviceUDID "$id" || true; sleep 5
    for side in 0 1; do
      # An iPad app cannot turn the screen itself.
      [ $side$device = 1iPad ] && { osascript -e 'tell application "Simulator" to activate' -e 'delay 1' -e 'tell application "System Events" to key code 123 using command down' || true; sleep 4; }
      for scene in start page reader site downloads failure tabs groups edit private bookmarks reading settings welcome fast extensions popup install; do
      SIMCTL_CHILD_SCENE=$scene SIMCTL_CHILD_SOLEN_FAST_MODE=off SIMCTL_CHILD_LANDSCAPE=$([ $device = iPhone ] && echo $side || echo 0) xcrun simctl launch --terminate-running-process "$id" com.solen.demo -AppleLanguages "(${DEMO_LANGUAGE:-tr})" -SolenFastMode none $([ $scene = welcome ] || echo "-SolenWelcomed YES") > /dev/null
      sleep $([ $scene = tabs ] && echo 40 || echo 16)
      xcrun simctl io "$id" screenshot --type=png "$1/$device-$([ $side = 1 ] && echo landscape || echo portrait)-$scene.png" 2> /dev/null
    done; done
    xcrun simctl shutdown "$id"
  done
  find "$HOME/Library/Logs/DiagnosticReports" -name 'Demo*' -exec cp {} "$1/" \; 2> /dev/null || true
  ls -l "$1"
}
if [ "${2:-}" = demo ]; then demo "$1"; else framework "$1"; fi
