#!/usr/bin/env bash
# INV-61 on main: the shared accumulator binder (inv22/Current), then the award proofs.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
shared=$(cd "$here/../../inv22/Current" && pwd)
lean=${LEAN:-lean}
solc=${SOLC_039:-solc-0.8.39}
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
python3 -B "$shared/check.py" "$solc"
python3 -B "$here/index_check.py" "$solc"
cp "$shared/Accumulator.lean" "$shared/Cohort.lean" "$here/Award.lean" "$here/IndexFees.lean" "$work/"
cd "$work"
export LEAN_PATH="$work"
"$lean" -DwarningAsError=true -o Accumulator.olean Accumulator.lean > /dev/null
"$lean" -DwarningAsError=true -o Cohort.olean Cohort.lean > /dev/null
"$lean" -DwarningAsError=true -o Award.olean Award.lean > axioms.log
"$lean" -DwarningAsError=true IndexFees.lean >> axioms.log
cat axioms.log
if grep -Ev "^'[^']+' (does not depend on any axioms|depends on axioms: \[(propext|Classical.choice|Quot.sound)(, (propext|Classical.choice|Quot.sound))*\])$" axioms.log; then
  echo 'Unexpected Lean axiom audit output' >&2
  exit 1
fi
echo 'PASS: INV-61 fixed-award order independence, index preview/payment correspondence and shortfall on main 4e35331bcc'
