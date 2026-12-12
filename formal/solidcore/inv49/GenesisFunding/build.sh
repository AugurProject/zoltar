#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_035:-solc-0.8.35}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
work=$(realpath "$1")
# Rebuild the inherited source projection against the revision for which its
# binders were written, then compile this checkout's genesis proof against it.
baseline=4fcfefef47760a989745423f0fa8c5d182ebbcfd
# Current source identity for the public entry, native token calls and reporter writes.
git -C "$repo" diff --exit-code "$baseline" -- solidity/contracts/{Constants,ERC20,GenesisReputationToken,ReputationToken,Zoltar,SafeERC20Ops}.sol \
  solidity/contracts/statoblast/{QuestionForker,QuestionLedger,SecurityPoolReporterLedger,SecurityPoolQuestionMap,SecurityPoolPersistentMap,SecurityPoolFrozenHistory}.sol
python3 -IB "$here/bind.py" "$repo" "$solc" --current "$work/current-rescue.lean" > "$work/current-source.lean"
python3 -I -B "$here/../FundingHistory/bind-source.py" "$repo" > /dev/null
pins="$work/pins"
mkdir "$pins"
git -C "$repo" archive "$baseline" solidity/contracts docs/reference/invariants.html \
  formal/solidcore/inv{39,49,64} | tar -x -C "$pins"
base="$pins/formal/solidcore"
# Compile the archived proofs with their reviewed PR3 migration where the archived
# bytes are the registered pre-migration snapshot; other archived bytes stay as is.
mkdir "$base/inv-pr3"
cp "$repo/formal/solidcore/inv-pr3/"{pr3_reviewed.py,sources.json,lineage.json} "$base/inv-pr3/"
(cd "$repo" && python3 -IB formal/solidcore/inv-pr3/pr3_reviewed.py overlay "$pins")
mkdir -p "$base/inv49/GenesisFunding"
cp "$here/bind.py" "$base/inv49/GenesisFunding/bind.py"
(
  export GIT_DIR="$(git -C "$repo" rev-parse --absolute-git-dir)"
  export GIT_WORK_TREE="$pins"
  cd "$pins"
  python3 -I -B "$base/inv49/GenesisFunding/bind.py" "$pins" "$solc" > "$work/Inv49GenesisSource.lean"
  python3 -I -B "$base/inv49/bind-source.py" "$pins" "$solc" > "$work/Inv49Source.lean"
  python3 -I -B "$base/inv49/FundingHistory/bind-source.py" "$pins" > "$work/Inv49FundingSource.lean"
  python3 -I -B "$base/inv64/CanonicalRescue/bind.py" "$solc" > "$work/Inv64Source.lean"
  python3 -B "$base/inv39/FactoryHistory/check_catalogue.py" "$solc" \
    "$work/Inv39CurrentSource.lean" "$work/FactoryCatalogue.lean"
)

# Match the current compiler-derived constants against the imported model.
diff -u <(tail -n +2 "$work/Inv64Source.lean") <(tail -n +2 "$work/current-rescue.lean")
diff -u <(tail -n +2 "$work/Inv49GenesisSource.lean") <(tail -n +2 "$work/current-source.lean")
cp "$base/inv49/Inv49.lean" "$base/inv49/FundingHistory/Inv49FundingHistory.lean" \
  "$base/inv64/Inv64.lean" "$base/inv64/CanonicalRescue/CanonicalRescue.lean" \
  "$base/inv39/Inv39History.lean" "$base/inv39/Inv39Balances.lean" \
  "$base/inv39/FactoryHistory/FactoryHistory.lean" "$base/inv49/CanonicalFunding/CanonicalFunding.lean" "$here/GenesisFunding.lean" "$here/ExternalRep.lean" "$work/"
cp "$base/inv39/Current/Proof.lean" "$work/Inv39CurrentProof.lean"
cd "$work"
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
for module in Inv49Source Inv49FundingSource Inv49 Inv49FundingHistory Inv64Source Inv64 \
  CanonicalRescue Inv39History Inv39Balances Inv39CurrentSource Inv39CurrentProof \
  FactoryCatalogue FactoryHistory CanonicalFunding Inv49GenesisSource GenesisFunding ExternalRep; do
  "$lean" -DwarningAsError=true -o "$module.olean" "$module.lean"
done
