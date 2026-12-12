#!/usr/bin/env bash
set -euo pipefail

package=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
lean=$(command -v "${LEAN:-lean}")
lean=$("$lean" --print-prefix)/bin/lean
solc=$(realpath "$(command -v "${SOLC:-solc}")")
if [[ -n "${INV39_CACHE:-}" ]]; then
    cache=$(cd -- "$INV39_CACHE" && pwd)
fi

"$lean" --version | tee "$scratch/version"
rg -q 'version 4\.36\.0,' "$scratch/version"
cd -- "$package"
python3 bind.py "$solc" "$scratch/Inv39CurrentSource.lean"

# The pure arithmetic closure is two modules. Rebuild only those when no cache is supplied.
if [[ -n "${INV39_CACHE:-}" ]]; then
    test -f "$cache/Inv39History.olean"
    test -f "$cache/Inv39Balances.olean"
else
    cache=$scratch
    LEAN_PATH="$cache" "$lean" -o "$cache/Inv39History.olean" --root=.. ../Inv39History.lean
    LEAN_PATH="$cache" "$lean" -o "$cache/Inv39Balances.olean" --root=.. ../Inv39Balances.lean
fi

export LEAN_PATH="$scratch:$cache"
"$lean" -o "$scratch/Inv39CurrentSource.olean" "$scratch/Inv39CurrentSource.lean" --root="$scratch"
"$lean" -DwarningAsError=true -o "$scratch/Inv39CurrentProof.olean" Proof.lean | tee "$scratch/axioms"
"$lean" -DwarningAsError=true Ordinary.lean | tee -a "$scratch/axioms"
if rg -q 'sorryAx' "$scratch/axioms"; then
    exit 1
fi
printf '%s\n' 'Current INV-39 replay passed'
