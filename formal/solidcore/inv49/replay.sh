#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_039:-solc-0.8.39}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]] || {
  echo 'Expected Lean 4.36.0' >&2
  exit 1
}
scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv49.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

python3 -I -B "$here/bind-source.py" "$repo" "$solc" > "$work/Inv49Source.lean"
cp "$here/Inv49.lean" "$work/"
(
  cd "$work"
  unset LEAN_SRC_PATH
  export LEAN_PATH="$work"
  "$lean" -DwarningAsError=true -o Inv49Source.olean Inv49Source.lean
  "$lean" -DwarningAsError=true Inv49.lean | tee axioms.log
  python3 -I -B - <<'PY'
from pathlib import Path
import re

expected = {'Inv49.successfulAdmission', 'Inv49.seal_credit'}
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
