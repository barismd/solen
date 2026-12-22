# Solen derleme ortamı: her komuttan önce `source tools/env.sh`
# LC_ALL zorunlu: Türkçe yerel ayarda [a-z] "i" harfini kapsamadığı için depot_tools/cipd açılmıyor.
SOLEN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export SOLEN_ROOT LC_ALL=C.UTF-8 LANG=C.UTF-8
export DEPOT_TOOLS_METRICS=0 DEPOT_TOOLS_UPDATE=0
export PATH="$SOLEN_ROOT/depot_tools:$PATH"
