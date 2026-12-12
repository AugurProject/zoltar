#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean_prefix=$("${LEAN:-lean}" --print-prefix)
lean="$lean_prefix/bin/lean"
solc=$(realpath "$(command -v "${SOLC_039:-solc-0.8.39}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv67-reservation.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

python3 -I -B "$here/bind-source.py" "$repo" "$solc" > "$work/Inv66Source.lean"
(
  cd "$work"
  unset LEAN_SRC_PATH
  export LEAN_PATH="$work"
  mkdir Portfolio Maturity Reservation
  "$lean" -DwarningAsError=true -o Inv66Source.olean Inv66Source.lean
  "$lean" -DwarningAsError=true --root="$here/../../inv66" -o Inv66.olean "$here/../../inv66/Inv66.lean" > dependencies.log
  for module in Inv67 Portfolio/Model Portfolio/Proof Maturity/Reachability; do
    "$lean" -DwarningAsError=true --root="$here/.." -o "$module.olean" "$here/../$module.lean" >> dependencies.log
  done
  "$lean" -DwarningAsError=true --root="$here/.." -o Reservation/Proof.olean "$here/Proof.lean" | tee axioms.log
  python3 -I -B - <<'PY'
import re
from pathlib import Path

expected = {
    'Inv67.Reservation.' + name for name in (
        'zeroBurn_reserves', 'reserve_bound', 'Step.potential_bound',
        'Run.finite_potential', 'finite_redemption_bound', 'opening_allowance_of_charge',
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
    raise SystemExit(f'Missing axiom reports: {sorted(expected)}')
PY
)
printf 'INV-67 zero-burn reservation source bindings, Lean proofs passed\n'
