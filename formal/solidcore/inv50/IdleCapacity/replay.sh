#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_035:-solc-0.8.35}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
python3 -IB "$here/bind.py" "$repo" "$solc" > PinnedProjection.lean
cp "$here/../Current/PeriodFee.lean" "$here/../Checkpoints/Checkpoints.lean" "$here/../ExactIndex/ExactIndex.lean" "$here/IdleCapacity.lean" .
python3 -IB "$here/../Checkpoints/slice_proofs.py" "$here/../.."
for module in PinnedProjection PeriodFee PurchaseQuote FeeCarry Checkpoints ExactIndex; do
  "$lean" -DwarningAsError=true -o "$module.olean" "$module.lean"
done
"$lean" -DwarningAsError=true IdleCapacity.lean | tee reports
diff -u "$here/axioms.txt" reports
