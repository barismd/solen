# Solen build environment. Run `source tools/env.sh` before every command.
# LC_ALL is required: in the Turkish locale [a-z] does not match "i", which breaks depot_tools and cipd.
SOLEN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export SOLEN_ROOT LC_ALL=C.UTF-8 LANG=C.UTF-8
export DEPOT_TOOLS_METRICS=0 DEPOT_TOOLS_UPDATE=0
export PATH="$SOLEN_ROOT/depot_tools:$PATH"
