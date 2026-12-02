#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(realpath "$(command -v "${LEAN:?Set LEAN to the cached Lean executable}")")
solc=$(realpath "$(command -v "${SOLC:?Set SOLC to the cached solc executable}")")
[[ $("$lean" --githash) == 7e01a1bf5c70fc6167d49c345d3bf80596e9a79b ]] ||
  { echo 'Expected Lean 4.28.0 at the pinned revision' >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
python3 -I -B "$here/bind.py" "$repo" "$solc" > PinnedProjection.lean
cat PinnedProjection.lean
"$lean" -DwarningAsError=true -o PinnedProjection.olean PinnedProjection.lean
"$lean" -DwarningAsError=true --root="$here" "$here/OneResolutionFee.lean"
