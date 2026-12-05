#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
sc=$(realpath "${SC:?Set SC to a built DarkFlorist/solidity-lean checkout}")
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_035:-solc-0.8.35}")")

# Rebuild only the published INV-52 inputs and the PhysicalAppend extension.
if ! replay=$(SC="$sc" LEAN="$lean" SOLC_035="$solc" bash "$here/../replay.sh"); then
  printf '%s\n' "$replay" >&2
  exit 1
fi
printf '%s\n' "$replay"
first_line=${replay%%$'\n'*}
work=${first_line#Replay output }
test -f "$work/Inv52Source.olean"
cd "$work"
python3 -I -B "$here/layout.py" "$repo" "$solc" > Inv52PhysicalLayout.lean
cmp "$here/Inv52PhysicalLayout.lean" Inv52PhysicalLayout.lean

unset LEAN_PATH LEAN_SRC_PATH
export LEAN_PATH="$work:$sc/.lake/build/lib/lean"
while IFS=$'\t' read -r name revision; do
  test "$(git -C "$sc/.lake/packages/$name" rev-parse HEAD)" = "$revision"
  LEAN_PATH="$LEAN_PATH:$sc/.lake/packages/$name/.lake/build/lib/lean"
done < packages.tsv

cp "$here"/Inv52Physical*.lean .
for module in Inv52PhysicalLayout Inv52Physical Inv52PhysicalChecked; do
  "$lean" -j1 -DwarningAsError=true -o "$module.olean" "$module.lean" | tee "$module.log"
done
python3 -I -B - <<'PY'
import re
from pathlib import Path

expected = {
    'execute_model', 'append_frame', 'counter_write', 'row_write',
    'checked_writes_refine', 'checked_suffix_refines',
}
allowed = {'propext', 'Classical.choice', 'Quot.sound'}
for log in ('Inv52Physical.log', 'Inv52PhysicalChecked.log'):
    for line in Path(log).read_text().splitlines():
        if line == 'Checked append matched the physical storage words across both branches':
            continue
        match = re.fullmatch(
            r"'Inv52\.Physical\.(\w+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)",
            line,
        )
        assert match, f'Unexpected proof output: {line}'
        name, axioms = match.groups()
        assert not axioms or set(axioms.split(', ')) <= allowed, line
        expected.remove(name)
assert not expected, f'Missing axiom reports: {expected}'
PY
printf 'INV-52 physical append and retained-head frame checks passed\n'
