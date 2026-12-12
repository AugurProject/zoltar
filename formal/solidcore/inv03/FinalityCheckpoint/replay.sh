#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=${LEAN:-lean}
[[ $("$lean" --githash) == 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9 ]]
cd "$repo"
for input in solidity/contracts/statoblast/SecurityPoolSettlementState.sol solidity/contracts/statoblast/SecurityPoolMaturityMap.sol solidity/contracts/statoblast/SecurityPoolSettlementBook.sol formal/solidcore/inv03/OperandCaps/Caps.lean; do
    python3 -IB "$repo/formal/solidcore/inv-pr3/pr3_reviewed.py" check ab2fa088bf "$input"
done
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export LEAN_PATH="$work"
"$lean" -DwarningAsError=true -o "$work/Caps.olean" formal/solidcore/inv03/OperandCaps/Caps.lean
"$lean" -DwarningAsError=true -o "$work/Finality.olean" "$here/Finality.lean" > "$work/audit" || { cat "$work/audit"; exit 1; }
"$lean" -DwarningAsError=true "$here/QuestionWriter.lean" >> "$work/audit" || { cat "$work/audit"; exit 1; }
diff -u "$here/axioms.txt" "$work/audit"
cat "$work/audit"
