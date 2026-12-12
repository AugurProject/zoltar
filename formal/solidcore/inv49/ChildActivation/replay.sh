#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_035:-solc-0.8.35}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
work=$(mktemp -d /tmp/inv49-child-activation.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
base=$here/../..
python3 -I -B "$here/bind.py" "$repo" "$solc" > "$work/Inv49ChildActivationSource.lean"
printf "import Inv49ChildActivationSource\n" > "$work/Inv49ActivationSource.lean"
python3 -I -B "$here/../GenesisFunding/bind.py" "$repo" "$solc" > "$work/Inv49GenesisSource.lean"
python3 -I -B "$base/inv49/bind-source.py" "$repo" "$solc" > "$work/Inv49Source.lean"
python3 -I -B "$base/inv49/FundingHistory/bind-source.py" "$repo" > "$work/Inv49FundingSource.lean"
python3 -I -B "$base/inv64/CanonicalRescue/bind.py" "$solc" > "$work/Inv64Source.lean"
python3 -B "$base/inv39/FactoryHistory/check_catalogue.py" "$solc" \
  "$work/Inv39CurrentSource.lean" "$work/FactoryCatalogue.lean"

cp "$base/inv49/Inv49.lean" "$base/inv49/FundingHistory/Inv49FundingHistory.lean" \
  "$base/inv64/Inv64.lean" "$base/inv64/CanonicalRescue/CanonicalRescue.lean" \
  "$base/inv39/Inv39History.lean" "$base/inv39/Inv39Balances.lean" \
  "$base/inv39/FactoryHistory/FactoryHistory.lean" "$base/inv49/CanonicalFunding/CanonicalFunding.lean" "$here/../GenesisFunding/GenesisFunding.lean" "$here/"*.lean "$work/"
cp "$here/../Activation/Activation.lean" "$work/"
cp "$base/inv39/Current/Proof.lean" "$work/Inv39CurrentProof.lean"
cd "$work"
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
for module in Inv49Source Inv49FundingSource Inv49 Inv49FundingHistory Inv64Source Inv64 \
  CanonicalRescue Inv39History Inv39Balances Inv39CurrentSource Inv39CurrentProof \
  FactoryCatalogue FactoryHistory CanonicalFunding Inv49GenesisSource GenesisFunding Inv49ChildActivationSource Inv49ActivationSource Activation ChildActivation Examples; do
  "$lean" -DwarningAsError=true -o "$module.olean" "$module.lean"
done
"$lean" -DwarningAsError=true Audit.lean | tee axioms.log
diff -u "$here/axioms.txt" axioms.log
