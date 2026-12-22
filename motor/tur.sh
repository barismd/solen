#!/usr/bin/env bash
# GitHub Mac'inde motor derlemesinin bir turu. Adımlar: hazirla | kaynak | geri_yukle | derle | paketle
set -euo pipefail
export LC_ALL=en_US.UTF-8 DEPOT_TOOLS_METRICS=0 DEPOT_TOOLS_UPDATE=0
KOK="${GITHUB_WORKSPACE:?}"; IS="${RUNNER_TEMP:?}/motor"; SRC="$IS/src"; CIKTI="$SRC/out/ios"
SURUM="$(cat "$KOK/motor/surum")"; HEDEF="${HEDEF:-content_shell}"
export PATH="$IS/depot_tools:$PATH"
mkdir -p "$IS"

hazirla() {
  date +%s > "$IS/basladi"
  sysctl -n hw.ncpu hw.memsize; df -h /
  # Makine her işte sıfırdan gelir; seçili Xcode dışındakiler yer açmak için silinir.
  local sec; sec="$(cd "$(xcode-select -p)/../.." && pwd -P)"; echo "Xcode: $sec"; xcodebuild -version
  xcrun --sdk iphoneos --show-sdk-path
  for x in /Applications/Xcode*.app; do
    [ -e "$x" ] || continue
    [ "$(cd "$x" && pwd -P)" = "$sec" ] || sudo rm -rf "$x"
  done
  sudo rm -rf /Library/Developer/CoreSimulator/Volumes /Library/Developer/CoreSimulator/Cryptex /Library/Developer/CoreSimulator/Images "$HOME/Library/Android" 2>/dev/null || true
  df -h /
}
kaynak() {
  cd "$IS"
  git clone -q --depth 1 https://chromium.googlesource.com/chromium/tools/depot_tools.git
  "$IS/depot_tools/ensure_bootstrap"
  cp "$KOK/motor/gclient.py" .gclient
  local i
  for i in 1 2 3; do
    gclient sync --no-history --shallow --nohooks -D --revision "src@refs/tags/$SURUM" > "$IS/sync.log" 2>&1 && break
    tail -30 "$IS/sync.log"; [ "$i" = 3 ] && exit 1; sleep 20
  done
  gclient runhooks > "$IS/hooks.log" 2>&1 || { tail -60 "$IS/hooks.log"; exit 1; }
  # Her turda kaynak yeniden iner; tarihler sabitlenmezse ninja her şeyi baştan derler.
  find "$SRC" -print0 | xargs -0 touch -h -t 202601010000
  du -sh "$SRC"; df -h /
}
geri_yukle() {
  mkdir -p "$CIKTI"
  local f="$IS/indirilen/ios.tar.zst"
  if [ -f "$f" ]; then zstd -dc "$f" | tar -xf - -C "$SRC/out"; rm -f "$f"; du -sh "$CIKTI"; fi
}
derle() {
  cd "$SRC"
  cmp -s "$KOK/motor/args.gn" "$CIKTI/args.gn" || cp "$KOK/motor/args.gn" "$CIKTI/args.gn"
  gn gen out/ios
  local n=third_party/ninja/ninja; [ -x "$n" ] || n=ninja
  echo "kalan adim: $("$n" -C out/ios -n "$HEDEF" | tail -1 | cut -c1-120)"
  # İş 360 dakikada kesilir; sıkıştırma ve yükleme için pay bırakılır.
  local bitis=$(( $(cat "$IS/basladi") + ${DAKIKA:-315} * 60 )) kod=0
  NINJA_STATUS='[%f/%t %es] ' python3 "$KOK/motor/ninja_sureli.py" "$bitis" "$n" -C out/ios -k 50 "$HEDEF" > "$IS/ninja.log" 2>&1 &
  local pid=$!
  while kill -0 "$pid" 2>/dev/null; do sleep 60; tail -1 "$IS/ninja.log" | cut -c1-160; done
  wait "$pid" || kod=$?
  grep -n -A12 '^FAILED' "$IS/ninja.log" | head -150 || true
  tail -3 "$IS/ninja.log" | cut -c1-300; df -h /
  case "$kod" in
    0) echo "bitti=evet" >> "$GITHUB_OUTPUT" ;;
    75) echo "bitti=hayir" >> "$GITHUB_OUTPUT"; echo "Süre doldu, sonraki tur sürdürecek." ;;
    *) echo "bitti=hata" >> "$GITHUB_OUTPUT" ;;
  esac
}
paketle() {
  mkdir -p "$IS/yukle"
  tar --format pax -cf - -C "$SRC/out" ios | zstd -3 -T0 -q -o "$IS/yukle/ios.tar.zst"
  ls -lh "$IS/yukle"
}
"$1"
