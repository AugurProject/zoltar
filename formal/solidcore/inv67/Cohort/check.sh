#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
repo=$(git -C "$here" rev-parse --show-toplevel)
inv67=$(dirname "$here")
inv42="$inv67/../inv42"
sc=$(cd "${SC:?Set SC to the built SolidCore checkout}" && pwd -P)
lean_prefix=$("${LEAN:-lean}" --print-prefix)
lean="$lean_prefix/bin/lean"
solc=$(realpath "$(command -v "${SOLC_039:-solc-0.8.39}")")
export PATH="$lean_prefix/bin:$PATH"

[[ $("$lean" --githash) == 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9 ]]
[[ $(git -C "$sc" rev-parse HEAD) == e35dfa436c3855f16a9ed15d251ec5c640dd4399 ]]
test -f "$sc/.lake/build/lib/lean/SolidCore/Solidity/Checked.olean"
unset LEAN_PATH LEAN_SRC_PATH
core_path=$(cd "$sc" && "$lean_prefix/bin/lake" env printenv LEAN_PATH)

scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv67-cohort.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

cd "$repo"
sha256sum --strict -c "$here/settlement-inputs.sha256" "$inv42/solidity-inputs.sha256"

# Reuse the PooledRun source binders and its focused arithmetic input.
python3 -I -B "$inv67/Reservation/bind-source.py" "$repo" "$solc" > /dev/null
python3 -I -B "$inv67/PooledFrozen/bind-source.py" "$repo" "$solc" > "$work/Inv66Source.lean"
python3 -I -B - "$inv67/../inv07/Inv07Proved.lean" > "$work/Inv07Residual.lean" <<'PY'
import re
import sys
from pathlib import Path

source = Path(sys.argv[1]).read_text()
helper, = re.findall(r'^private (theorem residual .*?)(?=\n\n/--)', source, re.M | re.S)
print(f'import Lean\n\nnamespace Inv07\n{helper}\nend Inv07')
PY

cd "$work"
export LEAN_PATH="$work:$core_path"
lean_check=("$lean" -j1 -D Elab.async=false -DwarningAsError=true)
mkdir Maturity Portfolio Frozen Reservation Deposits Combined PooledFrozen PooledRun Cohort

# Build the published INV-42 model against the checked SolidCore inputs.
for module in PinnedMaturityBodies PinnedBranchBodies MaturityLeaf MaturityPrefix \
  MaturityMismatch MaturityCollapse MaturityPath MaturitySplit MaturityPersistence \
  MaturityCombined MaturityRetained MaturityReplacement MaturityParentReturn \
  MaturityParentPlacement RetainedRebuild MaturityInitial SplitModel SameModel; do
  "${lean_check[@]}" --root="$inv42/deps" -o "$module.olean" "$inv42/deps/$module.lean" >> dependencies.log
done
"${lean_check[@]}" --root="$inv42" -o Inv42.olean "$inv42/Inv42.lean" >> dependencies.log

"${lean_check[@]}" -o Inv66Source.olean Inv66Source.lean
"${lean_check[@]}" --root="$inv67/../inv66" -o Inv66.olean "$inv67/../inv66/Inv66.lean" >> dependencies.log
"${lean_check[@]}" -o Inv07Residual.olean Inv07Residual.lean
"${lean_check[@]}" --root="$inv67/../inv07/Current" -o Inv07Current.olean "$inv67/../inv07/Current/Current.lean" >> dependencies.log
for module in Inv67 Maturity/Reachability Portfolio/Model Portfolio/Proof Reservation/Proof \
  Deposits/Accounting Frozen/Accounting Combined/Accounting PooledFrozen/Accounting PooledRun/Accounting; do
  "${lean_check[@]}" --root="$inv67" -o "$module.olean" "$inv67/$module.lean" >> dependencies.log
done
for module in History Index Selection Examples; do
  "${lean_check[@]}" --root="$inv67" -o "Cohort/$module.olean" "$here/$module.lean"
done | tee cohort-axioms.log

python3 -I -B - <<'PY'
import re
from pathlib import Path

standard = {'propext', 'Classical.choice', 'Quot.sound'}
# Lean 4.36 replaces Lean.ofReduceBool/Lean.trustCompiler with per-proof certificate axioms. The only
# native proof in this closure is the private bv_decide lemma inv42/deps MaturitySplit.extractTwoSlots.
certificate = re.compile(r'MaturitySplit\.extractTwoSlots\._native\.bv_decide\.ax_\d+✝')
native = {'Writer.readback', 'Writer.step'}
expected = {
    'Run.accounted': standard,
    'Run.cohort_distinct': standard,
    'Run.prefix_delta': standard,
    'Projection.selects': standard,
    'Writer.readback': standard,
    'Writer.step': standard,
    'shared_deadline_wrap': standard,
}
reports = Path('cohort-axioms.log').read_text().strip()
for line in re.split(r"\n(?=')", reports):
    match = re.fullmatch(
        r"'Inv67\.Cohort\.([^']+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)",
        line,
        re.S,
    )
    if not match:
        raise SystemExit(f'Unexpected Lean output: {line}')
    name, axioms = match.groups()
    if name not in expected:
        raise SystemExit(f'Unexpected axiom report: {line}')
    extra = set(re.split(r',\s*', axioms or '')) - {''} - expected[name]
    certificates = {axiom for axiom in extra if name in native and certificate.fullmatch(axiom)}
    if extra - certificates or (name in native) != bool(certificates):
        raise SystemExit(f'Unexpected axiom report: {line}')
    expected.pop(name)
if expected:
    raise SystemExit(f'Missing axiom reports: {sorted(expected)}')
PY
printf 'INV-67 cohort source bindings, Lean proofs and example passed\n'
