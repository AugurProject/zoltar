#!/usr/bin/env bash
# INV-59 on main: the deferred-fee-cash binder, its mutation tests, then the Lean model and proofs.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
lean=${LEAN:-lean}
solc=${SOLC_039:-solc-0.8.39}
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
python3 -B "$here/check.py" "$solc"
(cd "$here" && python3 -B test_check.py 2>&1 | tail -1)
rm -rf "$here/__pycache__"
cp "$here/Main.lean" "$work/"
cd "$work"
"$lean" -DwarningAsError=true Main.lean > axioms.log
cat axioms.log
[[ $(grep -c "^'Inv59Main\." axioms.log) == 11 ]]
if grep -Ev "^'[^']+' (does not depend on any axioms|depends on axioms: \[(propext|Classical.choice|Quot.sound)(, (propext|Classical.choice|Quot.sound))*\])$" axioms.log; then
  echo 'Unexpected Lean axiom audit output' >&2
  exit 1
fi
echo 'PASS: INV-59 deferred fee cash binding, ownership, isolation, burn destination and revert retry on main 4e35331bcc'
