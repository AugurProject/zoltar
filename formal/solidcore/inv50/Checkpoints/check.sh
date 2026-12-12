#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean_prefix=$("${LEAN:-lean}" --print-prefix)
lean="$lean_prefix/bin/lean"
solc=$(realpath "$(command -v "${SOLC:-solc}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
work=$(mktemp -d /tmp/inv50-checkpoints.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
python3 -IB "$here/bind_source.py" "$repo" "$solc" > PinnedProjection.lean

# Compile just the independent arithmetic sections of the existing proofs.
current="$here/../Current"
cp "$current/PeriodFee.lean" .
python3 -IB "$here/slice_proofs.py" "$here/../.."
for module in PinnedProjection PeriodFee PurchaseQuote FeeCarry; do
  "$lean" -DwarningAsError=true -o "$module.olean" "$module.lean"
done
cp "$here/Checkpoints.lean" .
"$lean" -DwarningAsError=true Checkpoints.lean
