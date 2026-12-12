#!/usr/bin/env bash
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(command -v "${LEAN:-lean}")
lean=$("$lean" --print-prefix)/bin/lean
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
solc=$(realpath "$(command -v "${SOLC:-solc}")")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

# Use the inherited checker's own catalogue pin and the current Solidity files.
# The checker verifies each imported compiler input against that same Git revision.
inv66="$repo/formal/solidcore/inv66/bind-source.py"
baseline=$(python3 -IB -c 'import runpy, sys; print(runpy.run_path(sys.argv[1])["BASELINE"])' "$inv66")
mkdir -p "$work/binding/docs/reference"
git -C "$repo" show "$baseline:docs/reference/invariants.html" > "$work/binding/docs/reference/invariants.html"
ln -s "$repo/solidity" "$work/binding/solidity"
GIT_DIR=$(git -C "$repo" rev-parse --absolute-git-dir) python3 -IB "$inv66" "$work/binding" "$solc" > "$work/Inv66Source.lean"
python3 -IB "$here/bind-opening.py" "$repo" > "$work/Inv05OpeningSource.lean"
cp "$repo/formal/solidcore/inv66/Inv66.lean" "$here/Issuance.lean" "$here/FirstIssuance.lean" "$work/"
cd -- "$work"
export LEAN_PATH="$work"
"$lean" -DwarningAsError=true -o Inv66Source.olean Inv66Source.lean
"$lean" -DwarningAsError=true -o Inv66.olean Inv66.lean
"$lean" -DwarningAsError=true Issuance.lean
"$lean" -DwarningAsError=true -o Inv05OpeningSource.olean Inv05OpeningSource.lean
"$lean" -DwarningAsError=true FirstIssuance.lean
echo 'INV-05 incumbent and first issuance theorems passed'
