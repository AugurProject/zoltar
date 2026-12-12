#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
formal="$here/../.."
lean_prefix=$("${LEAN:-lean}" --print-prefix)
lean="$lean_prefix/bin/lean"
solc=$(realpath "$(command -v "${SOLC_039:-solc-0.8.39}")")
sc=$(realpath "${SOLIDCORE:?Set SOLIDCORE to the pinned checkout with built Mathlib dependencies}")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
[[ $(git -C "$sc" rev-parse HEAD) == e35dfa436c3855f16a9ed15d251ec5c640dd4399 ]]

scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv50-distribution.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
for lib in "$sc"/.lake/packages/*/.lake/build/lib/lean; do
  LEAN_PATH="$LEAN_PATH:$lib"
done

(cd "$repo" && sha256sum --strict --check "$here/SHA256SUMS")
python3 -IB "$formal/inv08/Current/bind_source.py" "$repo/solidity" "$solc"

cd "$work"
compile() {
  "$lean" -j1 -DwarningAsError=true -o "$1.olean" "$1.lean"
}
build() {
  local name
  name=$(basename "$1" .lean)
  cp -- "$1" "$name.lean"
  compile "$name"
}

# The audited current auction partition has the same arithmetic consumed
# by IndexFees. Compile only the lemma sources, independent of old replay drivers.
cat > Inv61Source.lean <<'LEAN'
import Std.Tactic

namespace Inv61

def partition (budget left own total : Nat) : Nat × Nat × Nat :=
  let leftBudget := budget * left / total
  let throughOwn := budget * (left + own) / total
  (leftBudget, throughOwn - leftBudget, budget - throughOwn)

end Inv61
LEAN
compile Inv61Source
build "$formal/inv61/Inv61.lean"
build "$formal/inv22/IndexFees.lean"

for source in "$formal/inv08"/{Inv08Schedule,Inv08Prefix,Inv08Expired}.lean \
  "$formal/inv08/Current/Inv08Current.lean" "$here/../Current"/{PeriodFee,PurchaseAccounting}.lean; do
  build "$source"
done

payout="$formal/inv59/Payout"
build "$payout/Model.lean"
sed 's/@BURN_ADDRESS@/0xDeaDbeefdEAdbeefdEadbEEFdeadbeEFdEaDbeeF/' "$payout/Source.lean.in" > Source.lean
compile Source
cp "$payout/Proof.lean" PayoutProof.lean
compile PayoutProof

for source in "$here"/{Allocation,Accounting,Controls}.lean; do
  build "$source"
done
