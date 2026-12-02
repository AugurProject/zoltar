#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_035:-solc-0.8.35}")")
sc=$(realpath "${SOLIDCORE:?Set SOLIDCORE to the built patched checkout}")
[[ $("$lean" --version) == 'Lean (version 4.28.0,'* ]]
[[ $(git -C "$sc" rev-parse HEAD) == 6f899b80263ba63aa69b46aed4907c9e37e0b06e ]]

scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv19.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
unset LEAN_SRC_PATH
export LEAN_PATH="$work:$sc/.lake/build/lib/lean"
for dir in "$sc"/.lake/packages/*/.lake/build/lib/lean; do
  LEAN_PATH="$LEAN_PATH:$dir"
done

python3 -IB "$here/bind_source.py" "$repo" "$solc" > "$work/Inv19Source.lean"
cp "$here/Inv19.lean" "$here/../inv62/Inv62Words.lean" "$work/"
(
  cd "$work"
  "$lean" -j1 -DwarningAsError=true -o Inv62Words.olean Inv62Words.lean
  "$lean" -j1 -DwarningAsError=true -o Inv19Source.olean Inv19Source.lean
  "$lean" -j1 -DwarningAsError=true Inv19.lean | tee axioms.log
  python3 -IB - <<'PY'
import re
from pathlib import Path

expected = {'Inv19.proceeds', 'Inv19.empty', 'Inv19.one_unit'}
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
