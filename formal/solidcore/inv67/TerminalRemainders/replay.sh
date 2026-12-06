#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_035:-solc-0.8.35}")")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
(cd "$repo" && python3 -IB formal/solidcore/inv-pr3/pr3_reviewed.py clean a533afbe2ca55d4e83e86bbcfde5d0673ed718b9 solidity/contracts \
  formal/solidcore/inv66/bind-source.py formal/solidcore/inv67/{Passive/bind,PublicQuote/bind-source}.py)
LEAN="$lean" SOLC_035="$solc" bash "$here/../PublicReservations/replay.sh" "$work"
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
