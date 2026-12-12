#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
(cd "$repo" && sha256sum --strict -c "$here/baseline.sha256")
lean=$("${LEAN:-lean}" --print-prefix)/bin/lean
[[ $("$lean" --githash) == 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9 ]]
arithmetic=$(realpath "${INV04_ARITHMETIC_CACHE:?Set to the Current arithmetic cache}")
maturity=${MATURITY_LEAN_PATH:?Set to the built INV-42 maturity and SolidCore module paths}
scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv04-holding.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
cd "$work"
unset LEAN_SRC_PATH
export LEAN_PATH="$work:$arithmetic:$maturity"
check=("$lean" -DwarningAsError=true)
"${check[@]}" --root="$here/../Current" -o Current.olean "$here/../Current/Current.lean"
"${check[@]}" --root="$here" "$here/HoldingIndex.lean"
echo 'INV-04 holding-index replay passed'
