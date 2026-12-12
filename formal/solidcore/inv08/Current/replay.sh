#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_039:-solc-0.8.39}")")
sc=$(realpath "${SOLIDCORE:?Set SOLIDCORE to the checkout with built Mathlib dependencies}")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
[[ $(git -C "$sc" rev-parse HEAD) == e35dfa436c3855f16a9ed15d251ec5c640dd4399 ]]

scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv08-current.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
for lib in "$sc"/.lake/packages/*/.lake/build/lib/lean; do
  LEAN_PATH="$LEAN_PATH:$lib"
done

python3 -IB "$here/bind_source.py" "$repo/solidity" "$solc"
(
  cd "$work"
  for math in Inv08Schedule Inv08Prefix Inv08Expired; do
    cp "$here/../$math.lean" .
    "$lean" -j1 -DwarningAsError=true -o "$math.olean" "$math.lean"
  done
  "$lean" -j1 -DwarningAsError=true "$here/Inv08Current.lean"
)
