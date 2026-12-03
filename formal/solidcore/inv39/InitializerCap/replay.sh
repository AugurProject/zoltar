#!/usr/bin/env bash
set -euo pipefail

package=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC:-solc}")")
solidcore=$(realpath "${SOLIDCORE:?Set SOLIDCORE to the patched SolidCore checkout}")
cache=$(realpath "${INV39_CACHE:?Set INV39_CACHE to a trusted staged helper source/olean directory}")
if [[ -n ${INV39_CURRENT_CACHE:-} ]]; then
    export INV39_CURRENT_CACHE="$(realpath "$INV39_CURRENT_CACHE")"
fi
export PATH="$(dirname "$lean"):$PATH"
export PYTHONDONTWRITEBYTECODE=1 LEAN_NUM_THREADS=1
"$lean" --version | tee "$scratch/version"
rg -q 'version 4\.28\.0,' "$scratch/version"
"$solc" --version | tee "$scratch/solc-version"
rg -q '^Version: 0\.8\.35\+commit\.47b9dedd\.' "$scratch/solc-version"

cd -- "$package/../CommittedWrites"
git -C "$solidcore" apply --reverse --check --include="*.lean" "$package/../../solidcore.patch"
python3 ../FactoryHistory/check_catalogue.py "$solc" "$scratch/Inv39CurrentSource.lean" "$scratch/FactoryCatalogue.lean"
python3 check_catalogue.py "$solc" "$solidcore" "$scratch"

library_path=$(cd "$solidcore" && env -u LEAN_PATH lake env printenv LEAN_PATH)
export LEAN_PATH="$scratch:$cache:$library_path"
python3 "$package/replay_helpers.py" "$cache" "$scratch" "$lean"

compile() {
    "$lean" --root="$2" -s 131072 -DmaxRecDepth=32768 -DwarningAsError=true -o "$scratch/$1.olean" "$3"
}
compile Inv39CurrentSource "$scratch" "$scratch/Inv39CurrentSource.lean"
compile FactoryCatalogue "$scratch" "$scratch/FactoryCatalogue.lean"
compile Inv39CurrentProof ../Current ../Current/Proof.lean
compile FactoryHistory ../FactoryHistory ../FactoryHistory/FactoryHistory.lean
for module in RepCalls InitWriters WordJournal Refinement Catalogue; do
    compile "$module" . "$module.lean"
done
for module in CapBinding CapPrefix CapReturn Install; do
    compile "$module" "$package" "$package/$module.lean"
done
# Reuse the checked constructor and metadata fixture definitions.
{
    echo 'import Install'
    sed -n '2,/^private def initializerChecks /{ /^private def initializerChecks /!p; }' CommittedExamples.lean
    cat "$package/InstallExample.lean.inc"
} > "$scratch/InstallExample.lean"
compile InstallExample "$scratch" "$scratch/InstallExample.lean"
compile CapAudit "$package" "$package/CapAudit.lean"
printf '%s\n' 'InitializerCap focused replay passed'
