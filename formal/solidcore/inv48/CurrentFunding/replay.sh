#!/usr/bin/env bash
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
root=$(cd -- "$here/../../../.." && pwd)
lean=${LEAN:-lean}
solc=${SOLC_039:-solc}
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT

version=$("$lean" --version)
[[ $version == 'Lean (version 4.36.0,'* ]] || { printf '%s\n' "$version" >&2; exit 1; }
python3 "$here/bind_source.py" "$root/solidity" "$solc" "$scratch/SourceConstants.lean"

cp "$here/Funding.lean" "$here/../Inv48Minimum.lean" "$here/../../inv03/Inv03Budget.lean" "$scratch/"
cd -- "$scratch"
export LEAN_PATH=$scratch
for module in SourceConstants Inv03Budget Inv48Minimum Funding; do
    "$lean" -DwarningAsError=true -o "$module.olean" "$module.lean" | tee "$module.log"
done

python3 - <<'PY'
import re
from pathlib import Path

log = Path('Funding.log').read_text()
names = {'one_raw_price_excluded', 'successfulPriceDomain', 'successfulFunding',
         'successfulFundingProductBound', 'successfulMinimumMonotone'}
allowed = {'propext', 'Quot.sound', 'Classical.choice'}
for name, axioms in re.findall(r"'Inv48.CurrentFunding.(\w+)' depends on axioms: \[(.*?)\]", log, re.S):
    if name not in names or set(axioms.replace(',', ' ').split()) - allowed:
        raise SystemExit(f'Unexpected theorem or axioms: {name}: {axioms}')
    names.remove(name)
if names:
    raise SystemExit(f'Missing theorem dependency report: {sorted(names)}')
PY
