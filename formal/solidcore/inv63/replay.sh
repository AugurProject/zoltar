#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_035:-solc-0.8.35}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv63-replay.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

python3 -I -B "$here/bind-source.py" "$repo" "$solc" > "$work/Inv63Source.lean"
cp "$here/Inv63.lean" "$here/Current.lean" "$work/"
(
  cd "$work"
  unset LEAN_SRC_PATH
  export LEAN_PATH="$work"
  "$lean" -j1 -DwarningAsError=true -o Inv63Source.olean Inv63Source.lean
  "$lean" -j1 -DwarningAsError=true -o Inv63.olean Inv63.lean > axioms.log
  "$lean" -j1 -DwarningAsError=true Current.lean >> axioms.log
  cat axioms.log
  python3 -I -B - <<'PY'
import re
from pathlib import Path

expected = {}
for axioms, names in (
    ({'propext', 'Quot.sound'}, (
        'Inv63.preserves', 'Inv63.reachable_valid', 'Inv63.export_submitted_history',
        'Inv63.export_all_claimed', 'Inv63.pending_blocks_export',
        'Inv63.Current.settle_account', 'Inv63.Current.transfer_balances',
        'Inv63.Current.committed_export', 'Inv63.Current.revised_export', 'Inv63.Current.pending_blocks_choice',
        'Inv63.Current.depleted_leaf_blocks_claim', 'Inv63.Current.claim_cohort_debit',
        'Inv63.Current.activation_to_export_trace', 'Inv63.Current.batch_repeat_trace',
        'Inv63.Current.retirement_to_export_trace', 'Inv63.Current.takeover_suffixes',
        'Inv63.Current.committed_choice_balances',
    )),
    ({'propext'}, (
        'Inv63.Current.history_rates', 'Inv63.Current.bid_takeover', 'Inv63.Current.choice_rollback', 'Inv63.submitted_history', 'Inv63.Current.zero_fill', 'Inv63.Current.positive_fill',
        'Inv63.Current.export_step_balances', 'Inv63.Current.batch_repeat_claim',
        'Inv63.Current.batch_repeat_unchanged',
    )),
    # Lean 4.36 core: Nat.instLawfulEqOrd/instTransOrd (Init.Data.Order.Ord) add Classical.choice; see README.
    ({'propext', 'Classical.choice', 'Quot.sound'}, ('Inv63.Current.freeze_export_account',)),
    (set(), ('Inv63.Current.repeat_claim',)),
):
    expected.update((name, axioms) for name in names)

for line in Path('axioms.log').read_text().splitlines():
    match = re.fullmatch(r"'([^']+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
    if not match:
        raise SystemExit(f'Unexpected audit output: {line}')
    name, axioms = match.groups()
    actual = set(axioms.split(', ')) if axioms else set()
    if name not in expected or actual != expected.pop(name):
        raise SystemExit(f'Unexpected axiom report: {line}')
if expected:
    raise SystemExit(f'Missing axiom reports: {expected}')
PY
  python3 -I -B - "$lean" <<'PY'
import re
import subprocess
import sys
from pathlib import Path

source = Path('Current.lean').read_text()
prefix = '  writeAccount settled owner { settled.accounts owner with exported := true'
write = prefix + ' }'
if source.count(write) != 1:
    raise SystemExit('Expected one export account write for the negative replay')

for field in ('free', 'fees'):
    marker = f'    rfl -- negative replay: {field}'
    if source.count(marker) != 1:
        raise SystemExit(f'Expected one retired export assertion for {field}')
    line = source[:source.index(marker)].count('\n') + 1
    mutant = source.replace(write, f'{prefix}, {field} := (s.accounts owner).{field} }}')
    path = Path('Mutant.lean')
    path.write_text(mutant)
    result = subprocess.run(
        [sys.argv[1], '-j1', '-DwarningAsError=true', str(path)],
        text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    if result.returncode == 0 or not re.search(
        rf'^Mutant\.lean:{line}:\d+: error: Tactic `rfl` failed', result.stdout, re.M
    ):
        raise SystemExit(f'Expected retired export assertion to reject dropped {field}:\n{result.stdout}')
    print(f'Retired export assertion rejected dropped {field} credit')
PY
)
printf 'INV-63 current catalogue, Solidity bindings, and Lean proofs passed\n'
