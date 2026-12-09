#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean_prefix=$("${LEAN:-lean}" --print-prefix)
lean="$lean_prefix/bin/lean"
solc=$(realpath "$(command -v "${SOLC_039:-solc}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]

scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv40-current.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

python3 -IB "$here/bind_source.py" "$repo/solidity" "$solc"
cp "$here/../Inv40Thresholds.lean" "$here/Inv40Current.lean" "$work/"
(
  cd "$work"
  unset LEAN_SRC_PATH
  export LEAN_PATH="$work"
  "$lean" -DwarningAsError=true -o Inv40Thresholds.olean Inv40Thresholds.lean
  "$lean" -DwarningAsError=true Inv40Current.lean
)
echo 'INV-40 checked branch reads, word operations, both getter formulas and both supply steps'
