#!/usr/bin/env bash
# Builds SolenUI.framework on a Mac: ui/build.sh OUT. The interface to the engine comes out of the engine patch.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; OUT="$1/SolenUI.framework"; WORK="$(mktemp -d)"
( cd "$WORK" && git init -q . && git apply --include='*/solen_ui_api.h' "$ROOT"/engine/patches/src/0011-*.patch )
mkdir -p "$OUT/tr.lproj"
xcrun --sdk iphoneos swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-ios26.0 -module-name SolenUI \
  -import-objc-header "$WORK/content/shell/browser/solen_ui_api.h" -emit-library -o "$OUT/SolenUI" \
  -Xlinker -install_name -Xlinker @rpath/SolenUI.framework/SolenUI "$ROOT"/ui/Sources/*.swift
plutil -convert binary1 -o "$OUT/tr.lproj/Localizable.strings" "$ROOT/ui/tr.lproj/Localizable.strings"
ls -l "$OUT"
