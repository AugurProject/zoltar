#!/usr/bin/env bash
set -euo pipefail

scope=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
parent=$(dirname "$scope")
formal=$(dirname "$parent")
repo=$(cd "$formal/../.." && pwd -P)
cd "$repo"
sha256sum --strict -c "$parent/solidity-inputs.sha256"
sed -n '/id="inv-42"/,/<\/details>/p' docs/reference/invariants.html |
  sha256sum --strict -c <(printf '%s  -\n' 2ed4077893e32de7d13d1ad521557a1f9021e9004d5ffbbaa052f6ef97a27430)

sc=$(cd "${SC:?Set SC to the built SolidCore checkout}" && pwd -P)
prefix=$("${LEAN:-lean}" --print-prefix)
lean="$prefix/bin/lean"
export PATH="$prefix/bin:$PATH"
[[ $("$lean" --githash) == 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9 ]]
[[ $(git -C "$sc" rev-parse HEAD) == e35dfa436c3855f16a9ed15d251ec5c640dd4399 ]]
unset LEAN_PATH LEAN_SRC_PATH
core_path=$(cd "$sc" && "$prefix/bin/lake" env printenv LEAN_PATH)
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
python3 -B "$scope/layout.py" "${SOLC:-solc}" "$build/Inv42PhysicalLayout.lean"
python3 -B "$formal/inv16/Getter/bind.py" "${SOLC:-solc}" "$build/Inv16GetterLayout.lean"
cd "$build"
export LEAN_PATH="$build:$core_path"
python3 -I -B "$scope/authenticate.py" "$repo" "$LEAN_PATH"
lean_check=("$lean" -j1 -D Elab.async=false -DwarningAsError=true)
compile() {
  local file=$1
  "${lean_check[@]}" --root="$(dirname "$file")" -o "$(basename "$file" .lean).olean" "$file"
}
for module in PinnedMaturityBodies PinnedBranchBodies MaturityLeaf MaturityPrefix \
  MaturityMismatch MaturityCollapse MaturityPath MaturitySplit MaturityPersistence \
  MaturityCombined MaturityRetained MaturityReplacement MaturityParentReturn \
  MaturityParentPlacement RetainedRebuild MaturityInitial SplitModel SameModel; do
  compile "$parent/deps/$module.lean"
done
compile "$parent/Inv42.lean"
for module in Inv16AncestorModel Inv16Ancestor Inv16AncestorSplit Inv16PathComposition Inv16ValidPops; do
  compile "$formal/inv16/Tree/$module.lean"
done
compile "$formal/inv16/Catalogue/Support/Inv16QuestionMapNonzero.lean"
compile "$build/Inv16GetterLayout.lean"
compile "$formal/inv16/Getter/Inv16Getter.lean"
compile "$formal/inv51/Storage/Inv51Layout.lean"
compile "$formal/inv51/Storage/Inv51Packed.lean"
compile "$build/Inv42PhysicalLayout.lean"
compile "$scope/Inv42Physical.lean" | tee axioms.log
python3 -I -B - <<'PYTHON'
import re
from pathlib import Path

standard = {'propext', 'Classical.choice', 'Quot.sound'}
# Lean 4.36 replaces Lean.ofReduceBool/Lean.trustCompiler with per-proof certificate axioms, named
# `<owner>._native.<tactic>.ax_<n>`. Each native theorem must use exactly its expected owners: the bv_decide
# lemma inv42/deps MaturitySplit.extractTwoSlots and, for the example, the local native_decide `example_separated`.
certificate = re.compile(r'(MaturitySplit\.extractTwoSlots\._native\.bv_decide|example_separated\._native\.native_decide)\.ax_\d+✝?')
split = 'MaturitySplit.extractTwoSlots._native.bv_decide'
native = dict.fromkeys(('positive_update', 'positive_residues', 'retained', 'permutation', 'inverse'), {split})
native['physical_example'] = {split, 'example_separated._native.native_decide'}
expected = dict.fromkeys((
    'public_appends', 'runs_appends', 'Appends.replay', 'Writes.noAllocation',
    'Writes.readback', 'Writes.oldCells', 'Writes.outside', 'Writes.counterPadding',
    'public_replay', 'word_runs', 'zero_sentinel', 'readback_queries', 'different_root_ids',
), standard)
expected.update(dict.fromkeys(native, standard))
for report in re.split(r"\n(?=')", Path('axioms.log').read_text(encoding='utf-8').strip()):
    match = re.fullmatch(
        r"'Inv42\.Physical\.([^']+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)",
        report, re.S,
    )
    if not match:
        raise SystemExit(f'Unexpected Lean output: {report}')
    theorem, axioms = match.groups()
    actual = set(re.split(r',\s*', axioms)) if axioms else set()
    if theorem not in expected:
        raise SystemExit(f'Unexpected axiom report: {report}')
    extra = actual - expected.pop(theorem)
    certificates = {axiom for axiom in extra if theorem in native and certificate.fullmatch(axiom)}
    owners = {certificate.fullmatch(axiom).group(1) for axiom in certificates}
    if extra - certificates or owners != native.get(theorem, set()):
        raise SystemExit(f'Unexpected axiom report: {report}')
if expected:
    raise SystemExit(f'Missing axiom reports: {sorted(expected)}')
PYTHON
cat > EmitFixtures.lean <<'LEAN'
import Inv42Physical
def main : IO Unit := Inv42.Physical.emitFixtures
LEAN
"${lean_check[@]}" --run EmitFixtures.lean > fixtures.jsonl
cd "$repo"
python3 -B "$scope/execute.py" "${SOLC:-solc}" "${ANVIL:-$repo/node_modules/.bin/anvil}" \
  "$parent/solidity-inputs.sha256" "$build/fixtures.jsonl"
