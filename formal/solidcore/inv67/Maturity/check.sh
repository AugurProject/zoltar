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
work=$(mktemp -d "$scratch/inv67-maturity.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

python3 -I -B "$here/bind-source.py" "$repo" "$solc" > "$work/Inv66Source.lean"
(
  cd "$work"
  unset LEAN_SRC_PATH
  export LEAN_PATH="$work"
  mkdir Maturity
  "$lean" -DwarningAsError=true -o Inv66Source.olean Inv66Source.lean
  "$lean" -DwarningAsError=true --root="$here/../../inv66" -o Inv66.olean "$here/../../inv66/Inv66.lean" > inv66-axioms.log
  "$lean" -DwarningAsError=true --root="$here/.." -o Inv67.olean "$here/../Inv67.lean" > inv67-axioms.log
  "$lean" -DwarningAsError=true --root="$here/.." -o Maturity/Reachability.olean "$here/Reachability.lean" | tee maturity-axioms.log
  "$lean" -DwarningAsError=true --root="$here/.." "$here/Examples.lean" | tee examples-axioms.log

  python3 -I -B - <<'PY'
import re
from pathlib import Path

expected = {
    'Inv67.Maturity.' + name for name in (
        'Reach.activeRun', 'deposits_funded_allowance', 'Step.report_closes_mint',
        'scheduled_mint_closed', 'checkpoint_at_deadline', 'checkpoint_after_deadline',
        'held_partial_burn_crosses_deadline',
    )
}
allowed = {'propext', 'Classical.choice', 'Quot.sound'}
for file in ('maturity-axioms.log', 'examples-axioms.log'):
    for line in Path(file).read_text().splitlines():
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
printf 'INV-67 maturity source bindings, Lean proofs and examples passed\n'
