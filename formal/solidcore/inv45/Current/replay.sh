#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(command -v "${LEAN:-lean}")
lean=$("$lean" --print-prefix)/bin/lean
solc=$(realpath "$(command -v "${SOLC_035:-solc}")")
mathlib=$(realpath "${MATHLIB:?Set MATHLIB to a checkout with built Lean 4.28.0 modules}")
[[ $("$lean" --version) == 'Lean (version 4.28.0,'* ]]

scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv45-current.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
unset LEAN_SRC_PATH
export LEAN_PATH="$work:$mathlib/.lake/build/lib/lean"
for lib in "$mathlib"/.lake/packages/*/.lake/build/lib/lean "$mathlib"/../*/.lake/build/lib/lean; do
  LEAN_PATH="$LEAN_PATH:$lib"
done

python3 -IB "$here/check.py" "$repo/solidity/contracts" "$solc" "$work/bytecode"
cd "$work"
# Reuse the complete pure bodies. Their old imports brought in historical
# execution models that the arithmetic and text lemmas do not use.
{
  printf '%s\n' 'import Mathlib.Tactic.Ring' 'import Mathlib.Data.Int.Basic'
  printf '%s\n' 'set_option linter.unusedSimpArgs false'
  for math in Arithmetic Decimal Text Labels; do
    sed '1{/^import /d;}' "$here/../Inv45$math.lean"
  done
} > Pure.lean
"$lean" -j1 -DwarningAsError=true -o Pure.olean Pure.lean
"$lean" -j1 -DwarningAsError=true "$here/Model.lean"
if [[ ${1:-} == --evm ]]; then
  python3 -B "$here/fixtures.py" "$work/bytecode" "${ANVIL:-anvil}"
fi
