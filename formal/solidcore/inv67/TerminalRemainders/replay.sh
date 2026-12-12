#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_039:-solc-0.8.39}")")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
(cd "$repo" && python3 -IB formal/solidcore/inv67/pins.py \
  formal/solidcore/inv66/bind-source.py formal/solidcore/inv67/{Passive/bind,PublicQuote/bind-source}.py)
LEAN="$lean" SOLC_039="$solc" bash "$here/../PublicReservations/replay.sh" "$work"
cd "$work"
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
mkdir RealizedPrincipal TerminalRemainders
"$lean" -DwarningAsError=true --root="$here/.." -o RealizedPrincipal/Realized.olean \
  "$here/../RealizedPrincipal/Realized.lean" > realized-audit
diff -u "$here/../RealizedPrincipal/axioms.txt" realized-audit
for module in Terminal ActualClaims; do
  "$lean" -DwarningAsError=true --root="$here/.." -o "TerminalRemainders/$module.olean" \
    "$here/$module.lean" | tee -a terminal-audit
done
diff -u "$here/axioms.txt" terminal-audit
