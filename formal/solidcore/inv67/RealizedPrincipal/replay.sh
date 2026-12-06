#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_035:-solc-0.8.35}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
(cd "$repo" && python3 -IB formal/solidcore/inv-pr3/pr3_reviewed.py clean a533afbe2ca55d4e83e86bbcfde5d0673ed718b9 solidity/contracts \
  formal/solidcore/inv66/bind-source.py formal/solidcore/inv67/{Passive/bind,PublicQuote/bind-source}.py)
python3 -IB "$here/../Passive/bind.py" "$repo" "$solc" > Inv66Source.lean
python3 -IB - "$here/../../inv07/Inv07Proved.lean" > Inv07Residual.lean <<'PY'
from pathlib import Path
import re
import sys

helper, = re.findall(r'^private (theorem residual .*?)(?=\n\n/--)', Path(sys.argv[1]).read_text(), re.M | re.S)
print(f'import Lean\nnamespace Inv07\n{helper}\nend Inv07')
PY
cp "$here/../../inv66/Inv66.lean" "$here/../../inv07/Current/Current.lean" .
mv Current.lean Inv07Current.lean
cp "$here/../Inv67.lean" .
for module in Inv66Source Inv66 Inv07Residual Inv07Current Inv67; do
  "$lean" -DwarningAsError=true -o "$module.olean" "$module.lean" > "$module.log"
done
for module in Maturity/Reachability Portfolio/Model Portfolio/Proof Reservation/Proof Deposits/Accounting \
    Frozen/Accounting Combined/Accounting PooledFrozen/Accounting PooledRun/Accounting \
    PublicQuote/Correspondence PooledQuote/Correspondence MixedPrincipal/Mixed OriginIndex/Origin AggregatePrincipal/Aggregate; do
  mkdir -p "$(dirname "$module")"
  "$lean" -DwarningAsError=true --root="$here/.." -o "$module.olean" "$here/../$module.lean" > "$module.log"
done
"$lean" -DwarningAsError=true "$here/Realized.lean" | tee reports
diff -u "$here/axioms.txt" reports
