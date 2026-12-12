#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_039:-solc-0.8.39}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
if (( $# == 0 )); then
  work=$(mktemp -d)
  trap 'rm -rf -- "$work"' EXIT
elif (( $# == 1 )); then
  work=$(realpath -m "$1")
  case "$work/" in "$repo/"*) echo 'Use a scratch directory outside the repository' >&2; exit 1 ;; esac
  mkdir -p "$work"
  if [[ -n $(ls -A "$work") ]]; then
    echo 'The scratch output directory must be empty' >&2
    exit 1
  fi
else
  echo 'Usage: replay.sh [scratch-output-directory]' >&2
  exit 1
fi
cd "$work"
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
(
  cd "$repo"
  LEAN="$lean" SOLC_039="$solc" python3 -IB "$here/../ScheduledClaims/check.py"
)
python3 -IB "$here/../OrdinaryPrefixes/bind_recipient.py" "$repo"
python3 -IB "$here/bind_escrow.py" "$repo"
python3 -IB "$here/../Passive/bind.py" "$repo" "$solc" > Inv66Source.lean
python3 -IB - "$here/../../inv07/Inv07Proved.lean" > Inv07Residual.lean <<'PY'
from pathlib import Path
import re
import sys

helper, = re.findall(r'^private (theorem residual .*?)(?=\n\n/--)', Path(sys.argv[1]).read_text(), re.M | re.S)
print(f'import Lean\nnamespace Inv07\n{helper}\nend Inv07')
PY
cp "$here/../../inv66/Inv66.lean" "$here/../../inv07/Current/Current.lean" .
mv Current.lean Inv07Current.lean
cp "$here/../Inv67.lean" .
for module in Inv66Source Inv66 Inv07Residual Inv07Current Inv67; do
  "$lean" -DwarningAsError=true -o "$module.olean" "$module.lean" > "$module.log"
done
for module in Maturity/Reachability Portfolio/Model Portfolio/Proof Reservation/Proof Deposits/Accounting \
    Frozen/Accounting Combined/Accounting PublicQuote/Correspondence PublicRun/Correspondence \
    PooledFrozen/Accounting PooledRun/Accounting PooledQuote/Correspondence MixedPrincipal/Mixed \
    OriginIndex/Origin AggregatePrincipal/Aggregate ScheduledClaims/Selection OrdinaryPrefixes/Proof; do
  mkdir -p "$(dirname "$module")"
  "$lean" -DwarningAsError=true --root="$here/.." -o "$module.olean" "$here/../$module.lean" > "$module.log"
done
mkdir PublicReservations
for module in Escrow Projection Endpoint Certificate; do
  "$lean" -DwarningAsError=true --root="$here/.." -o "PublicReservations/$module.olean" "$here/$module.lean" | tee -a reports
done
diff -u "$here/axioms.txt" reports
