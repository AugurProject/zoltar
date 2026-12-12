#!/usr/bin/env bash
# INV-22 on main: the accumulator binder, its mutation tests, then the Lean witness and proofs.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
lean=${LEAN:-lean}
solc=${SOLC_039:-solc-0.8.39}
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
python3 -B "$here/check.py" "$solc"
python3 -B "$here/test_check.py" 2>&1 | tail -1
rm -rf "$here/__pycache__"
cp "$here/Accumulator.lean" "$here/Cohort.lean" "$work/"
cd "$work"
export LEAN_PATH="$work"
"$lean" -DwarningAsError=true -o Accumulator.olean Accumulator.lean > axioms.log
"$lean" -DwarningAsError=true -o Cohort.olean Cohort.lean >> axioms.log
cat axioms.log
if grep -Ev "^'[^']+' (does not depend on any axioms|depends on axioms: \[(propext|Classical.choice|Quot.sound)(, (propext|Classical.choice|Quot.sound))*\])$" axioms.log; then
  echo 'Unexpected Lean axiom audit output' >&2
  exit 1
fi
echo 'PASS: INV-22 accumulator binding, conservation and dust bound on main 4e35331bcc'
