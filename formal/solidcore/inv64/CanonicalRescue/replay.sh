#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../../../.." && pwd)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_039:-solc-0.8.39}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv64-canonical.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

python3 -I -B "$here/bind.py" "$solc" > "$work/Inv64Source.lean"
cp "$here/../Inv64.lean" "$here/CanonicalRescue.lean" "$here/Examples.lean" "$work/"
cd "$work"
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
for module in Inv64Source Inv64 CanonicalRescue; do
  "$lean" -j1 -DwarningAsError=true -o "$module.olean" "$module.lean" | tee -a axioms.log
done
"$lean" -j1 -DwarningAsError=true Examples.lean | tee -a axioms.log
python3 -I -B - <<'PY'
import re
from pathlib import Path

standard = {'propext', 'Classical.choice', 'Quot.sound'}
arithmetic = {'propext', 'Quot.sound'}
expected = {
    'Inv64.rescue_success': arithmetic,
    'Inv64.stale_rollback': {'propext'},
    'Inv64.short_rollback': standard,
    'Inv64.suffix_rollback': {'propext'},
    'Inv64.threshold_exact': standard,
    'Inv64.funded_rescue': set(),
    'Inv64.CanonicalRescue.transferFrom_success': arithmetic,
    'Inv64.CanonicalRescue.ordinaryRescue_success': arithmetic,
    'Inv64.CanonicalRescue.Examples.child_finite': set(),
    'Inv64.CanonicalRescue.Examples.genesis_infinite': set(),
}
for line in Path('axioms.log').read_text().splitlines():
    match = re.fullmatch(r"'([^']+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
    if not match:
        raise SystemExit(f'Unexpected audit output: {line}')
    name, axioms = match.groups()
    actual = set(axioms.split(', ')) if axioms else set()
    if actual != expected.pop(name, None):
        raise SystemExit(f'Unexpected axiom report: {line}')
if expected:
    raise SystemExit(f'Missing axiom reports: {expected}')
PY
printf 'INV-64 canonical ordinary rescue source bindings and Lean checks passed\n'
