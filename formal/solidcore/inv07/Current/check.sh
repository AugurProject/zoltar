#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(command -v "${LEAN:-lean}")
solc=$(command -v "${SOLC_035:-solc-0.8.35}")
lean=$("$lean" --print-prefix)/bin/lean
solc=$(cd "$(dirname "$solc")" && printf '%s/%s\n' "$PWD" "$(basename "$solc")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
scratch=$(cd "${TMPDIR:-/tmp}" && pwd -P)
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv07-current.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

inv66="$repo/formal/solidcore/inv66"
python3 -I -B "$inv66/bind-source.py" "$repo" "$solc" > "$work/Inv66Source.lean"

# Compile the original arithmetic helper without its historical generated dependencies.
python3 -I -B - "$here/../Inv07Proved.lean" > "$work/Inv07Residual.lean" <<'PY'
import re
import sys
from pathlib import Path

source = Path(sys.argv[1]).read_text()
helper, = re.findall(r'^private (theorem residual .*?)(?=\n\n/--)', source, re.M | re.S)
print(f'import Lean\n\nnamespace Inv07\n{helper}\nend Inv07')
PY

(
  cd "$work"
  cp "$inv66/Inv66.lean" Inv66.lean
  unset LEAN_SRC_PATH
  export LEAN_PATH="$work"
  "$lean" -DwarningAsError=true -o Inv07Residual.olean Inv07Residual.lean
  "$lean" -DwarningAsError=true -o Inv66Source.olean Inv66Source.lean
  "$lean" -DwarningAsError=true -o Inv66.olean Inv66.lean > inv66-axioms.log
  "$lean" -DwarningAsError=true "$here/Current.lean" | tee axioms.log
  python3 -I -B - <<'PY'
import re
from pathlib import Path

expected = {
    'Inv07.Current.' + name for name in (
        'funded_partial', 'uncarried_partial', 'active_partial', 'partial_reservation',
        'frozen_partial', 'active_last',
        'frozen_last', 'last_reservation', 'zero_release', 'frozen_zero',
    )
}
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
printf 'Current INV-07 source bindings and Lean checks passed\n'
