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
work=$(mktemp -d "$scratch/inv67.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

python3 -I -B "$here/Reservation/bind-source.py" "$repo" "$solc" > "$work/Inv66Source.lean"
(
  cd "$work"
  unset LEAN_SRC_PATH
  export LEAN_PATH="$work"
  "$lean" -DwarningAsError=true -o Inv66Source.olean Inv66Source.lean
  "$lean" -DwarningAsError=true --root="$here/../inv66" -o Inv66.olean "$here/../inv66/Inv66.lean" > inv66-axioms.log
  "$lean" -DwarningAsError=true --root="$here" -o Inv67.olean "$here/Inv67.lean" | tee axioms.log
  "$lean" -DwarningAsError=true "$here/Examples.lean"
  mkdir Portfolio Maturity Reservation Deposits
  for module in Model Proof Examples; do
    "$lean" -DwarningAsError=true --root="$here" -o "Portfolio/$module.olean" "$here/Portfolio/$module.lean" | tee -a axioms.log
  done
  for module in Maturity/Reachability Reservation/Proof; do
    "$lean" -DwarningAsError=true --root="$here" -o "$module.olean" "$here/$module.lean"
  done
  "$lean" -DwarningAsError=true --root="$here" "$here/Deposits/Accounting.lean" | tee -a axioms.log
  python3 -I -B - <<'PY'
import re
from pathlib import Path

expected = {
    'Inv67.' + name for name in (
        'quote_source', 'funded_iff_requiredCash', 'Step.keeps_funded',
        'finite_potential', 'finite_redemption_bound', 'no_profit_zero_holdings',
    )
}
expected.update('Inv67.Portfolio.' + name for name in (
    'Step.keeps_unlisted_weight', 'question_quote_source', 'Step.potential_bound',
    'aggregate_quote_bound', 'finite_redemption_bound', 'no_profit_zero_holdings',
))
expected.update('Inv67.Deposits.' + name for name in (
    'step_cash', 'run_cash', 'run_redemption_cash', 'deposits_of_zero_opening_cash',
    'deposits_of_zero_opening_weight', 'deposits_of_opening_cash_covered',
    'ledger_of_run', 'Ledger.accounting', 'Ledger.potential_budget_iff',
    'Ledger.deposits_of_rounding_budget',
))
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
printf 'INV-67 source bindings, Lean proofs and examples passed\n'
