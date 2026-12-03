#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$("${LEAN:-lean}" --print-prefix)/bin/lean
[[ $("$lean" --githash) == 7e01a1bf5c70fc6167d49c345d3bf80596e9a79b ]]
arithmetic=$(realpath "${INV04_ARITHMETIC_CACHE:?Use the INV-04 Current arithmetic modules}")
maturity=${MATURITY_LEAN_PATH:?Use the INV-42 maturity and SolidCore module paths}
cd "$repo"
sha256sum --strict -c formal/solidcore/inv04/HoldingIndex/baseline.sha256
for input in inv04/HoldingIndex/HoldingIndex.lean inv03/OperandCaps/Caps.lean; do
    git show "7a874174db:formal/solidcore/$input" | cmp - "formal/solidcore/$input"
done
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export LEAN_PATH="$work:$arithmetic:$maturity"
for input in inv04/Current/Current inv04/HoldingIndex/HoldingIndex inv03/OperandCaps/Caps; do
    src="$repo/formal/solidcore/$input.lean"
    "$lean" --root="$(dirname "$src")" -DwarningAsError=true -o "$work/${input##*/}.olean" "$src"
done
"$lean" --root="$here" -DwarningAsError=true "$here/Checkpoint.lean" > "$work/audit"
diff -u "$here/axioms.txt" "$work/audit"
cat "$work/audit"
