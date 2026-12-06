#!/usr/bin/env bash
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
baseline=25f1666dd129c4d7d29853a1f408026d1dbc941a
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC:-solc}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
[[ $("$solc" --version) == *'Version: 0.8.35+commit.47b9dedd'* ]]
work=$(mktemp -d /tmp/inv64-rejected-deposit.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
git -C "$repo" diff --exit-code "$baseline" -- solidity/contracts
base=$work/inputs
mkdir "$base"
git -C "$repo" archive "$baseline" -- solidity/contracts docs/reference/invariants.html \
    formal/solidcore/inv39/{Current,FactoryHistory,Inv39Balances.lean,Inv39History.lean} \
    formal/solidcore/inv58 formal/solidcore/inv64 | tar -x -C "$base"
# Archived proofs compile with their reviewed PR3 migration where the archived bytes
# are the registered pre-migration snapshot; other archived bytes stay historical.
mkdir "$base/formal/solidcore/inv-pr3"
cp "$repo/formal/solidcore/inv-pr3/"{pr3_reviewed.py,sources.json,lineage.json} "$base/formal/solidcore/inv-pr3/"
(cd "$repo" && python3 -IB formal/solidcore/inv-pr3/pr3_reviewed.py overlay "$base")
export GIT_DIR
GIT_DIR=$(git -C "$repo" rev-parse --absolute-git-dir)
source=$base/formal/solidcore
export PYTHONDONTWRITEBYTECODE=1
python3 "$source/inv39/FactoryHistory/check_catalogue.py" "$solc" \
    "$work/Inv39CurrentSource.lean" "$work/FactoryCatalogue.lean"
python3 -I -B "$here/check_sources.py" "$source" "$work" "$solc"

cd "$work"
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
compile() {
    cp -- "$2" "$1.lean"
    "$lean" -j1 -DwarningAsError=true -o "$1.olean" "$1.lean"
}
for module in Inv39CurrentSource FactoryCatalogue Inv64Source; do
    "$lean" -j1 -DwarningAsError=true -o "$module.olean" "$module.lean"
done
compile Inv39History "$source/inv39/Inv39History.lean"
compile Inv39Balances "$source/inv39/Inv39Balances.lean"
compile Inv39CurrentProof "$source/inv39/Current/Proof.lean"
compile FactoryHistory "$source/inv39/FactoryHistory/FactoryHistory.lean"
compile Inv64 "$source/inv64/Inv64.lean"
compile CanonicalRescue "$source/inv64/CanonicalRescue/CanonicalRescue.lean"
compile Inv58 "$source/inv58/Inv58.lean"
compile Accounting "$source/inv58/Withdrawal/Accounting.lean"
compile Canonical "$source/inv58/CanonicalWithdrawal/Canonical.lean"
compile SupplyHistory "$source/inv64/SupplyHistory/SupplyHistory.lean"
compile DepositRead "$source/inv64/DepositRead/DepositRead.lean"
compile CombinedDeposit "$source/inv64/CombinedDeposit/CombinedDeposit.lean"
compile RejectedDeposit "$here/RejectedDeposit.lean"
compile Examples "$here/Examples.lean"
cp -- "$here/Audit.lean" Audit.lean
"$lean" -j1 -DwarningAsError=true Audit.lean
printf '%s\n' 'INV-64 RejectedDeposit scoped replay passed'
