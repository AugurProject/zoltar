#!/usr/bin/env bash
set -euo pipefail

package=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd -- "$package/../../../.." && pwd)
lean=$(command -v "${LEAN:-lean}")
lean=$("$lean" --print-prefix)/bin/lean
solc=$(command -v "${SOLC:-solc}")
anvil=${ANVIL:-}
if [[ -z "$anvil" ]]; then
    anvil=$(command -v anvil || true)
fi
if [[ -z "$anvil" && -d "$repo/node_modules" ]]; then
    anvil=$(find "$repo/node_modules" -name anvil -type f -print -quit)
fi
if [[ -z "$anvil" ]]; then
    printf '%s\n' 'Set ANVIL to the Anvil executable with Osaka support.' >&2
    exit 1
fi

anvil=$(realpath "$(command -v "$anvil")")

scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
cd -- "$package"
"$lean" --version | tee "$scratch/version"
rg -q 'version 4\.36\.0,' "$scratch/version"
"$lean" -o "$scratch/Model.olean" Model.lean
LEAN_PATH="$scratch" "$lean" -DwarningAsError=true Proof.lean | tee "$scratch/axioms"
python3 -u check.py "$solc" "$anvil" "$scratch/Bindings.lean"
LEAN_PATH="$scratch" "$lean" "$scratch/Bindings.lean"
echo 'Lean proof, axiom allowlist and compiler constant bindings passed'
