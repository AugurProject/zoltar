#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
sc=$(realpath "${SC:?Set SC to the built patched SolidCore checkout}")
lean=$(command -v "${LEAN:-lean}")
lean=$("$lean" --print-prefix)/bin/lean
solc=$(command -v "${SOLC_035:-solc-0.8.35}" || command -v "${SOLC_035:-solc}")
solc=$(realpath "$solc")
[[ $("$lean" --version) == 'Lean (version 4.28.0,'* ]]
[[ $(git -C "$sc" rev-parse HEAD) == 6f899b80263ba63aa69b46aed4907c9e37e0b06e ]]

work=$(mktemp -d /tmp/inv19-close.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
unset LEAN_SRC_PATH
export LEAN_PATH="$work:$sc/.lake/build/lib/lean"
for dir in "$sc"/.lake/packages/*/.lake/build/lib/lean; do
  LEAN_PATH="$LEAN_PATH:$dir"
done

python3 -IB "$here/lower.py" "$repo" "$solc" "$work"
cp "$here/../Inv19.lean" "$here/../../inv62/Inv62Words.lean" "$here/Close.lean" "$work/"
cd "$work"
for module in Inv62Words Inv19Source Inv19 CloseSource; do
  "$lean" -j1 -DwarningAsError=true -o "$module.olean" "$module.lean"
done
"$lean" -j1 -DwarningAsError=true Close.lean | tee axioms.log
python3 -IB - <<'PY'
import re
from pathlib import Path

expected = {'Inv19.Close.reconcile', 'Inv19.Close.one_unit'}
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
