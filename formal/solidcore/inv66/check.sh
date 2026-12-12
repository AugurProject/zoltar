#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_039:-solc-0.8.39}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv66.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

python3 -I -B "$here/bind-source.py" "$repo" "$solc" > "$work/Inv66Source.lean"
(
  cd "$work"
  unset LEAN_SRC_PATH
  export LEAN_PATH="$work"
  "$lean" -DwarningAsError=true -o Inv66Source.olean Inv66Source.lean
  "$lean" -DwarningAsError=true "$here/Inv66.lean" | tee axioms.log
  python3 -I -B - <<'PY'
import re
from pathlib import Path

expected = {
    'Inv66.' + name for name in (
        'existing_mint', 'zero_supply_mint', 'partial_redemption', 'last_question_burn',
        'mint_dust', 'carry_escrow', 'mint_backing', 'partial_release_is_nonlast',
        'funded_release', 'raw_payout_floor', 'uncarried_release',
    )
}
allowed = {'propext', 'Classical.choice', 'Quot.sound'}
for line in Path('axioms.log').read_text().splitlines():
    match = re.fullmatch(r"'([^']+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
    if not match:
        raise SystemExit(f'Unexpected Lean output: {line}')
    name, axioms = match.groups()
    if name not in expected or (axioms and set(axioms.split(', ')) - allowed):
        raise SystemExit(f'Unexpected axiom report: {line}')
    expected.remove(name)
if expected:
    raise SystemExit(f'Missing axiom reports: {expected}')
PY
)
printf 'INV-66 source bindings and Lean checks passed\n'
