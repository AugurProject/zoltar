#!/usr/bin/env bash
set -euo pipefail

package=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC:-solc}")")
factory=$(realpath "${INV39_FACTORY_CACHE:?Set INV39_FACTORY_CACHE to the trusted FactoryExecution replay outputs}")
dependencies=${LEAN_PATH:?Set LEAN_PATH to the FactoryExecution helper and SolidCore library paths}
export LEAN_PATH="$scratch:$factory:$dependencies"
export PYTHONDONTWRITEBYTECODE=1 LEAN_NUM_THREADS=1

"$lean" --version | tee "$scratch/version"
rg -q 'version 4\.36\.0,' "$scratch/version"
"$solc" --version | tee "$scratch/solc-version"
rg -q '^Version: 0\.8\.35\+commit\.47b9dedd\.' "$scratch/solc-version"

cd -- "$package"
python3 -B bind.py "$solc" "$scratch/LifetimeABI.lean"
cmp "$scratch/Inv39CurrentSource.lean" "$factory/Inv39CurrentSource.lean"
python3 -B ../FactoryExecution/lower.py "$solc" "$scratch/FactorySource.lean"
cmp "$scratch/FactorySource.lean" "$factory/FactorySource.lean"

compile() {
    "$lean" --root="$1" -s 131072 -DmaxRecDepth=32768 -DwarningAsError=true -o "$scratch/$2.olean" "$3"
}

compile .. Inv39History ../Inv39History.lean
compile .. Inv39Balances ../Inv39Balances.lean
compile "$scratch" Inv39CurrentSource "$scratch/Inv39CurrentSource.lean"
compile ../Current Inv39CurrentProof ../Current/Proof.lean
compile "$scratch" FactorySource "$scratch/FactorySource.lean"
compile ../FactoryExecution Execution ../FactoryExecution/Execution.lean
compile "$scratch" LifetimeABI "$scratch/LifetimeABI.lean"
python3 -B replay_public.py "$lean" "$scratch" "$factory"
for module in Lifetime CurrentApproval PublicEntry InitializerAuthority Source Scenario; do
    compile "$package" "$module" "$module.lean"
done
"$lean" -s 131072 -DmaxRecDepth=32768 -DwarningAsError=true Audit.lean > "$scratch/axioms.txt"
diff -u axioms.txt "$scratch/axioms.txt"
cat "$scratch/axioms.txt"
printf '%s\n' 'TokenLifetime replay passed'
