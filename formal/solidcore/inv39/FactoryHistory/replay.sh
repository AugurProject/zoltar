#!/usr/bin/env bash
set -euo pipefail

package=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC:-solc}")")

"$lean" --version | tee "$scratch/version"
rg -q 'version 4\.36\.0,' "$scratch/version"
cd -- "$package"
export PYTHONDONTWRITEBYTECODE=1
python3 check_catalogue.py "$solc" "$scratch/Inv39CurrentSource.lean" "$scratch/FactoryCatalogue.lean"
python3 check_alias_writer.py "$solc"

export LEAN_PATH="$scratch"
compile() {
    "$lean" -DwarningAsError=true -o "$scratch/$1.olean" --root="$2" "$3"
}
compile Inv39History .. ../Inv39History.lean
compile Inv39Balances .. ../Inv39Balances.lean
compile Inv39CurrentSource "$scratch" "$scratch/Inv39CurrentSource.lean"
compile Inv39CurrentProof ../Current ../Current/Proof.lean
compile FactoryCatalogue "$scratch" "$scratch/FactoryCatalogue.lean"
compile FactoryHistory . FactoryHistory.lean
compile Examples . Examples.lean
compile Audit . Audit.lean
printf '%s\n' 'FactoryHistory scoped replay passed'
