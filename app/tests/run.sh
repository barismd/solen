#!/usr/bin/env bash
# Tries app/processes.m and app/helper.m on a simulator, on a Mac, with a small program in place of the engine. Simulators run any code,
# so what iOS makes of signed code is played (see app.m); only a device shows that.
set -euo pipefail; export LC_ALL=en_US.UTF-8
HERE="$(cd "$(dirname "$0")" && pwd)"; WORK="$(mktemp -d)"; APP="$WORK/Test.app"; PAGE="$APP/PlugIns/SolenPage.appex"; mkdir -p "$PAGE"
build() { xcrun --sdk iphonesimulator clang -target arm64-apple-ios26.0-simulator -ffreestanding -Os -Wall -Werror -fblocks -fobjc-exceptions -fexceptions -fno-objc-arc -Wno-objc-method-access -Wno-incompatible-library-redeclaration '-DVERSION="test"' -ObjC -framework Foundation -framework UIKit -o "$@"; }
build "$APP/Test" "$HERE"/app.m "$HERE"/../box.m
build "$PAGE/SolenPage" "$HERE"/engine.m "$HERE"/../{helper,box}.m "$HERE"/../common.c
python3 - "$HERE/.." "$APP" "$PAGE" <<'P'
import sys, plistlib
sys.path.insert(0, sys.argv[1]); import package
base = dict(CFBundleVersion="1", CFBundleShortVersionString="1", CFBundleInfoDictionaryVersion="6.0", CFBundleDevelopmentRegion="en", MinimumOSVersion="26.0", CFBundleSupportedPlatforms=["iPhoneSimulator"], DTPlatformName="iphonesimulator", UIDeviceFamily=[1, 2])
plistlib.dump(base | dict(CFBundleExecutable="Test", CFBundleName="Test", CFBundleIdentifier="com.solen.test", CFBundlePackageType="APPL"), open(sys.argv[2] + "/Info.plist", "wb"))
plistlib.dump(base | package.PAGE | dict(CFBundleExecutable="SolenPage", CFBundleName="SolenPage", CFBundleDisplayName="Page", CFBundleIdentifier="com.solen.test.page"), open(sys.argv[3] + "/Info.plist", "wb"))
P
codesign -f -s - "$PAGE"; codesign -f -s - "$APP"
id="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"]; print(next(x["udid"] for k in sorted(d, reverse=True) if "iOS" in k for x in d[k] if "iPhone" in x["name"]))')"
xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" > /dev/null; xcrun simctl install "$id" "$APP"
bad=0
try() { xcrun simctl launch --console --terminate-running-process "$id" com.solen.test "$@" > /dev/null 2>&1 || true; cat "$(xcrun simctl get_app_container "$id" com.solen.test data)/Documents/log.txt" | tee "$WORK/log"; grep -q '^\[test\] END 0' "$WORK/log" || { echo "=== FAILED: $*"; bad=1; }; }
again() { xcrun simctl uninstall "$id" com.solen.test; xcrun simctl install "$id" "$APP"; }
try - 1 long
try y 1;      again
try n 1 long; again
try y 1; try n 1; again   # What worked the last time works no more.
try d 2; try d 0; again   # No way: one process, and the next start does not try.
try leave 1; sleep 3; if pgrep -fl SolenPage; then echo "=== FAILED: helpers outlive the app"; bad=1; fi
rm -r "$APP/PlugIns"; codesign -f -s - "$APP"; again; try - 0
# Helpers crash on purpose, the app never.
python3 - "$HOME"/Library/Logs/DiagnosticReports/Test*.ips <<'P' || bad=1
import sys, json
reports = [p for p in sys.argv[1:] if "*" not in p]
for p in reports:
    r = json.loads(open(p).read().split("\n", 1)[1]); print("=== the app crashed:", r.get("asi"), r.get("exception"))
    for f in r["threads"][r["faultingThread"]]["frames"][:20]: print("  ", r["usedImages"][f["imageIndex"]].get("name"), f.get("symbol"), f["imageOffset"])
sys.exit(bool(reports))
P
xcrun simctl shutdown "$id"; exit $bad
