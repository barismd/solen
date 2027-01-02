#!/usr/bin/env bash
# One round of the engine build on a GitHub Mac. Steps: prepare | sync | restore | check | build | shard | join | pack
# SOLEN_RELEASE=1 adds release.gn: about a day of work for one machine, so several share it (engine-release.yml).
set -euo pipefail
export LC_ALL=en_US.UTF-8 DEPOT_TOOLS_METRICS=0 DEPOT_TOOLS_UPDATE=0
ROOT="${GITHUB_WORKSPACE:?}"; WORK="${RUNNER_TEMP:?}/engine"; SRC="$WORK/src"; OUT="$SRC/out/ios"
VERSION="$(cat "$ROOT/engine/VERSION")"; GOAL="${SOLEN_TARGET:-content_shell}"
# Chromium's scripts read the environment (run_bindgen.py refuses to run when TARGET is set), so ours carry a prefix.
unset TARGET
export PATH="$WORK/depot_tools:$PATH"
mkdir -p "$WORK"

prepare() {
  date +%s > "$WORK/started"
  sysctl -n hw.ncpu hw.memsize; df -h /
  # Every job gets a fresh machine; Xcodes other than the selected one are removed to free disk space.
  local keep; keep="$(cd "$(xcode-select -p)/../.." && pwd -P)"; echo "Xcode: $keep"; xcodebuild -version
  xcrun --sdk iphoneos --show-sdk-path
  for x in /Applications/Xcode*.app; do
    [ -e "$x" ] || continue
    [ "$(cd "$x" && pwd -P)" = "$keep" ] || sudo rm -rf "$x"
  done
  sudo rm -rf "$HOME/Library/Android" || true
  # The iOS simulator runtime stays: Chromium's asset catalog step needs it.
  xcrun simctl runtime list || true
  df -h /
}
sync() {
  cd "$WORK"
  git clone -q --depth 1 https://chromium.googlesource.com/chromium/tools/depot_tools.git
  "$WORK/depot_tools/ensure_bootstrap"
  cp "$ROOT/engine/gclient.py" .gclient
  local i
  for i in 1 2 3; do
    gclient sync --no-history --shallow --nohooks -D --revision "src@refs/tags/$VERSION" > "$WORK/sync.log" 2>&1 && break
    tail -30 "$WORK/sync.log"; [ "$i" = 3 ] && exit 1; sleep 20
  done
  gclient runhooks > "$WORK/hooks.log" 2>&1 || { tail -60 "$WORK/hooks.log"; exit 1; }
  python3 "$ROOT/engine/patches.py" apply "$SRC"
  # Sources are downloaded again every round; without fixed dates ninja would rebuild everything.
  find "$SRC" -print0 | xargs -0 touch -h -t 202601010000
  du -sh "$SRC"; df -h /
}
restore() {
  mkdir -p "$OUT"
  local f="$WORK/downloaded/ios.tar.zst"
  if [ -f "$f" ]; then zstd -dc "$f" | tar -xf - -C "$SRC/out"; rm -f "$f"; du -sh "$OUT"; fi
  python3 "$ROOT/engine/patches.py" stamp "$SRC" "$OUT"
}
# The asset catalog step is the very last one in the plan. Try the same tool on a tiny catalog first, so a
# missing Xcode component fails in minutes instead of after a day of compiling.
check_actool() {
  local d="$WORK/actool"; rm -rf "$d"; mkdir -p "$d/Assets.xcassets/Probe.colorset"
  echo '{"info":{"author":"xcode","version":1}}' > "$d/Assets.xcassets/Contents.json"
  echo '{"colors":[{"idiom":"universal","color":{"color-space":"srgb","components":{"red":"1","green":"0","blue":"0","alpha":"1"}}}],"info":{"author":"xcode","version":1}}' > "$d/Assets.xcassets/Probe.colorset/Contents.json"
  python3 "$SRC/build/toolchain/apple/compile_xcassets.py" -O ios -p iphoneos -e device -t 16.0 -T com.apple.product-type.application \
    -P "$d/partial.plist" -o "$d/Assets.car" "$d/Assets.xcassets"
  ls -l "$d/Assets.car"
}
configure() {
  cd "$SRC"
  cat "$ROOT/engine/args.gn" $([ -n "${SOLEN_RELEASE:-}" ] && echo "$ROOT/engine/release.gn") > "$WORK/args.gn"
  cmp -s "$WORK/args.gn" "$OUT/args.gn" || cp "$WORK/args.gn" "$OUT/args.gn"
  gn gen out/ios
  n=third_party/ninja/ninja; [ -x "$n" ] || n=ninja
}
# Compiles the files our patches touch, so a mistake in a patch shows up within minutes.
check_patched() {
  local goals
  # Every object made from these files, for the phone and for the build tools on the Mac.
  goals="$("$n" -C out/ios -t query $(python3 "$ROOT/engine/patches.py" sources | sed 's|^|../../|') | awk '/^[^ ]/{o=0} /^  outputs:/{o=1;next} o{print $1}' | grep '\.o$' | grep -v unittests | sort -u)"
  echo "$goals"
  "$n" -C out/ios -k 0 $goals > "$WORK/patched.log" 2>&1 || { grep -n -A25 '^FAILED' "$WORK/patched.log" | cut -c1-600 | head -200; exit 1; }
  tail -1 "$WORK/patched.log" | cut -c1-200
}
check() {
  local n; configure
  local sdk; for sdk in iphoneos iphonesimulator; do
    xcrun --sdk $sdk clang++ -fobjc-arc -arch arm64 $([ $sdk = iphoneos ] && echo -miphoneos-version-min=16.0 || echo -mios-simulator-version-min=16.0) \
      -framework Foundation -framework QuartzCore "$ROOT/engine/check/layers.mm" -o "$WORK/layers-$sdk" && echo "links: $sdk"
  done
  local id; id="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"]; print(next(x["udid"] for k in sorted(d, reverse=True) if "iOS" in k for x in d[k] if "iPhone" in x["name"]))')"
  xcrun simctl boot "$id" && xcrun simctl bootstatus "$id" > /dev/null
  xcrun simctl spawn "$id" "$WORK/layers-iphonesimulator" || echo "::warning::The layer check failed in the simulator"
  xcrun simctl shutdown "$id" || true
  check_patched
}
# Compiles until done, failed or out of time; sets `code` (75: out of time).
run_ninja() {
  # GitHub kills the job at 360 minutes; leave room to compress and upload.
  local deadline=$(( $(cat "$WORK/started") + ${SOLEN_MINUTES:-315} * 60 ))
  NINJA_STATUS='[%f/%t %es] ' python3 "$ROOT/engine/ninja_timed.py" "$deadline" "$n" -C out/ios -k 50 "$@" > "$WORK/ninja.log" 2>&1 &
  local pid=$!; code=0
  while kill -0 "$pid" 2>/dev/null; do sleep 60; tail -1 "$WORK/ninja.log" | cut -c1-160; done
  wait "$pid" || code=$?
  grep -n -A12 '^FAILED' "$WORK/ninja.log" | head -150 || true
  # Only for the reader: if this failed, hours of finished work would not be kept.
  { tail -3 "$WORK/ninja.log" | cut -c1-300; df -h /; } || true
}
# shard INDEX COUNT: compiles one part of all object files. Unfinished parts are left to the joining machine.
shard() {
  local n code goals; configure
  goals="$("$n" -C out/ios -t inputs "$GOAL" | grep '\.o$' | python3 "$ROOT/engine/shards.py" goals "$1" "$2")"
  echo "objects in this part: $(wc -l <<< "$goals")"
  # Too many names for a command line.
  printf 'include build.ninja\nbuild solen_part: phony %s\n' "$(tr '\n' ' ' <<< "$goals")" > out/ios/part.ninja
  run_ninja -f part.ninja solen_part
  rm out/ios/part.ninja
  [ "$code" = 0 ] || [ "$code" = 75 ] || echo "::warning::This part had failures"
}
# Puts the parts of all machines together.
join() {
  local d logs=(); mkdir -p "$OUT"
  for d in "$WORK"/downloaded/*/; do
    zstd -dc "$d/ios.tar.zst" | tar -xf - -C "$SRC/out"; rm "$d/ios.tar.zst"
    cp "$OUT/.ninja_log" "$OUT/.ninja_deps" "$d"; logs+=("$d")
  done
  python3 "$ROOT/engine/shards.py" merge "$OUT" "${logs[@]}"
  python3 "$ROOT/engine/patches.py" stamp "$SRC" "$OUT"
  du -sh "$OUT"; df -h /
}
build() {
  local n code; configure
  echo "remaining: $("$n" -C out/ios -n "$GOAL" | tail -1 | cut -c1-120)"
  check_actool
  check_patched
  # Everything written in Rust waits for these small generated files; stop within minutes if they cannot be made.
  "$n" -C out/ios gen/third_party/boringssl/raw_bssl_sys_bindings/bindgen.rs gen/build/rust/allocator/allocator_impls_ffi_generator/bindings.rs | tail -40 | cut -c1-1500
  run_ninja "$GOAL"
  case "$code" in
    0) echo "result=done" >> "$GITHUB_OUTPUT" ;;
    75) echo "result=partial" >> "$GITHUB_OUTPUT"; echo "Deadline reached; the next round continues." ;;
    *) echo "result=failed" >> "$GITHUB_OUTPUT" ;;
  esac
}
pack() {
  mkdir -p "$WORK/upload"
  tar --format pax -cf - -C "$SRC/out" ios | zstd -3 -T0 -q -o "$WORK/upload/ios.tar.zst"
  # The finished app alone, for app/package.py.
  if [ "${1:-}" = done ]; then
    # What the licences of the engine's parts ask for: their texts go with every copy.
    ( cd "$SRC" && python3 tools/licenses/licenses.py license_file --target-os ios --format txt --gn-out-dir out/ios --gn-target //content/shell:content_shell "$OUT/content_shell.app/Licenses.txt" )
    mkdir -p "$WORK/app"; tar --format pax -cf - -C "$OUT" content_shell.app | zstd -10 -T0 -q -o "$WORK/app/content_shell.tar.zst"; ls -lh "$WORK/app"
  fi
  ls -lh "$WORK/upload"
}
"$@"
