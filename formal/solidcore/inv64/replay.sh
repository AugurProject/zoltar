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
work=$(mktemp -d "$scratch/inv64.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

python3 -I -B "$here/bind-source.py" "$repo" "$solc" > "$work/Inv64Source.lean"
cp "$here/Inv64.lean" "$work/"
(
  cd "$work"
  unset LEAN_SRC_PATH
  export LEAN_PATH="$work"
  "$lean" -j1 -DwarningAsError=true -o Inv64Source.olean Inv64Source.lean
  "$lean" -j1 -DwarningAsError=true Inv64.lean | tee axioms.log
  python3 -I -B - <<'PY'
import re
from pathlib import Path

expected = {'Inv64.rescue_success', 'Inv64.stale_rollback', 'Inv64.short_rollback',
            'Inv64.suffix_rollback', 'Inv64.threshold_exact', 'Inv64.funded_rescue'}
allowed = {'propext', 'Classical.choice', 'Quot.sound'}
for line in Path('axioms.log').read_text().splitlines():
    match = re.fullmatch(r"'([^']+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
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
printf 'INV-64 source bindings and Lean checks passed\n'
