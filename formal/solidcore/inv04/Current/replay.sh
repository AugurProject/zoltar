#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean_prefix=$("${LEAN:-lean}" --print-prefix)
lean=$(realpath "$lean_prefix/bin/lean")
solc=$(realpath "$(command -v "${SOLC_035:-solc}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]] || {
  echo 'Expected Lean 4.36.0' >&2
  exit 1
}
scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv04-current.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

python3 -IB "$here/bind_source.py" "$repo" "$solc" "$work"
(
  cd "$work"
  unset LEAN_SRC_PATH
  export LEAN_PATH="$work"
  for module in Inv04Constants Inv04Arithmetic Inv66Source Inv66; do
    "$lean" -DwarningAsError=true -o "$module.olean" "$module.lean"
  done
  "$lean" -DwarningAsError=true "$here/Current.lean"
)
echo 'INV-04 checked the projected writer induction and least-cash read domains'
