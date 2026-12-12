#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_035:-solc-0.8.35}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]

work=$(mktemp -d /tmp/inv20.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
python3 -IB "$here/bind_source.py" "$repo" "$solc" > "$work/Inv20Source.lean"
(
  cd "$work"
  "$lean" -DwarningAsError=true -o Inv20Source.olean Inv20Source.lean
  "$lean" -DwarningAsError=true "$here/Inv20.lean" | tee axioms.log
  python3 -IB - <<'PY'
import re
from pathlib import Path

expected = {'eligible_iff', 'cooldown', 'acceptance_precedes_close',
            'same_time_keeps_tuple', 'selected', 'delayed_engine_request', 'boundaries',
            'expiry_does_not_change_eligibility', 'closing_exposure', 'selected_before_close', 'delayed_native_close'}
allowed = {'propext', 'Classical.choice', 'Quot.sound'}
for line in Path('axioms.log').read_text().splitlines():
    match = re.fullmatch(r"'Inv20\.(\w+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
    if not match:
        raise SystemExit(f'Unexpected audit output: {line}')
    name, axioms = match.groups()
    if name not in expected or (axioms and set(axioms.split(', ')) - allowed):
        raise SystemExit(f'Unexpected axiom report: {line}')
    expected.remove(name)
if expected:
    raise SystemExit(f'Missing axiom reports: {expected}')
PY
)
