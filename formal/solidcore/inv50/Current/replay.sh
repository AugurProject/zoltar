#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
inv08="$here/../../inv08"
lean_prefix=$("${LEAN:-lean}" --print-prefix)
lean="$lean_prefix/bin/lean"
solc=$(realpath "$(command -v "${SOLC_039:-solc-0.8.39}")")
sc=$(realpath "${SOLIDCORE:?Set SOLIDCORE to the checkout with built Mathlib dependencies}")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
[[ $(git -C "$sc" rev-parse HEAD) == e35dfa436c3855f16a9ed15d251ec5c640dd4399 ]]

scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv50-current.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
for lib in "$sc"/.lake/packages/*/.lake/build/lib/lean; do
  LEAN_PATH="$LEAN_PATH:$lib"
done

(cd "$repo" && sha256sum --strict --check "$here/SHA256SUMS")
python3 -IB "$inv08/Current/bind_source.py" "$repo/solidity" "$solc"

cd "$work"
for source in "$inv08"/{Inv08Schedule,Inv08Prefix,Inv08Expired}.lean \
  "$inv08/Current/Inv08Current.lean" "$here/PeriodFee.lean"; do
  cp "$source" .
  name=$(basename "$source" .lean)
  "$lean" -j1 -DwarningAsError=true -o "$name.olean" "$name.lean"
done
cp "$here/PurchaseAccounting.lean" .
"$lean" -j1 -DwarningAsError=true -o PurchaseAccounting.olean PurchaseAccounting.lean
"$lean" -j1 -DwarningAsError=true "$here/AggregateWitness.lean"
