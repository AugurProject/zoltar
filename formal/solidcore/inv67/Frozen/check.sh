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
work=$(mktemp -d "$scratch/inv67-frozen.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

python3 -I -B "$here/bind-source.py" "$repo" "$solc" > "$work/Inv66Source.lean"
# Compile the original arithmetic helper without its historical generated dependencies.
python3 -I -B - "$here/../../inv07/Inv07Proved.lean" > "$work/Inv07Residual.lean" <<'PY'
import re
import sys
from pathlib import Path

source = Path(sys.argv[1]).read_text()
helper, = re.findall(r'^private (theorem residual .*?)(?=\n\n/--)', source, re.M | re.S)
print(f'import Lean\n\nnamespace Inv07\n{helper}\nend Inv07')
PY

(
  cd "$work"
  unset LEAN_SRC_PATH
  export LEAN_PATH="$work"
  mkdir Maturity
  "$lean" -DwarningAsError=true -o Inv66Source.olean Inv66Source.lean
  "$lean" -DwarningAsError=true --root="$here/../../inv66" -o Inv66.olean "$here/../../inv66/Inv66.lean" > inv66-axioms.log
  "$lean" -DwarningAsError=true --root="$here/.." -o Inv67.olean "$here/../Inv67.lean" > inv67-axioms.log
  "$lean" -DwarningAsError=true --root="$here/.." -o Maturity/Reachability.olean "$here/../Maturity/Reachability.lean" > maturity-axioms.log
  "$lean" -DwarningAsError=true -o Inv07Residual.olean Inv07Residual.lean
  "$lean" -DwarningAsError=true --root="$here/../../inv07/Current" -o Inv07Current.olean "$here/../../inv07/Current/Current.lean" > inv07-axioms.log
  "$lean" -DwarningAsError=true --root="$here/.." "$here/Accounting.lean" | tee frozen-axioms.log

  python3 -I -B - <<'PY'
import re
from pathlib import Path

expected = {
    'Inv67.Frozen.' + name for name in (
        'withdraw_source', 'quote_source', 'burn_source', 'burn_bound', 'finite_withdrawal_bound',
        'reservation_outputs', 'reserved_withdrawal_bound', 'matured_withdrawal_bound',
    )
}
allowed = {'propext', 'Classical.choice', 'Quot.sound'}
for file in ('frozen-axioms.log',):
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
printf 'INV-67 frozen source bindings and Lean proofs passed\n'
