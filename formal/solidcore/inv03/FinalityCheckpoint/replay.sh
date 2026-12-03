#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=${LEAN:-lean}
[[ $("$lean" --githash) == 7e01a1bf5c70fc6167d49c345d3bf80596e9a79b ]]
cd "$repo"
for input in solidity/contracts/statoblast/SecurityPoolSettlementState.sol solidity/contracts/statoblast/SecurityPoolMaturityMap.sol solidity/contracts/statoblast/SecurityPoolSettlementBook.sol formal/solidcore/inv03/OperandCaps/Caps.lean; do
    git show "ab2fa088bf:$input" | cmp - "$input"
done
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export LEAN_PATH="$work"
"$lean" -DwarningAsError=true -o "$work/Caps.olean" formal/solidcore/inv03/OperandCaps/Caps.lean
"$lean" -DwarningAsError=true -o "$work/Finality.olean" "$here/Finality.lean" > "$work/audit" || { cat "$work/audit"; exit 1; }
"$lean" -DwarningAsError=true "$here/QuestionWriter.lean" >> "$work/audit" || { cat "$work/audit"; exit 1; }
diff -u "$here/axioms.txt" "$work/audit"
cat "$work/audit"
