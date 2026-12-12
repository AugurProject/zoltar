#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
# Let elan select the toolchain before changing into the scratch directory.
lean_prefix=$("${LEAN:-lean}" --print-prefix)
lean="$lean_prefix/bin/lean"
solc=$(realpath "$(command -v "${SOLC_039:-solc-0.8.39}")")
if [[ $("$lean" --version) != 'Lean (version 4.36.0,'* ]]; then
  echo 'Expected Lean 4.36.0' >&2
  exit 1
fi

scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv46.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

python3 -E -B "$here/test_binding.py"
python3 -I -B "$here/bind_source.py" "$repo" "$solc" > "$work/Inv46Source.lean"
cp "$here/Inv46.lean" "$here/Inv46Tests.lean" "$work/"
(
  cd "$work"
  unset LEAN_SRC_PATH
  export LEAN_PATH="$work"
  "$lean" -j1 -DwarningAsError=true -o Inv46Source.olean Inv46Source.lean
  "$lean" -j1 -DwarningAsError=true -o Inv46.olean Inv46.lean | tee axioms.log
  python3 -I -B - <<'PY'
import re
from pathlib import Path

expected = {'Inv46.catalogue', 'Inv46.runoff_fork', 'Inv46.snapshot_start',
            'Inv46.one_below', 'Inv46.reachable_valid'}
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
  "$lean" -j1 -DwarningAsError=true Inv46Tests.lean
)
printf 'INV-46 claim, source, fixtures, proof and regression checks passed\n'
