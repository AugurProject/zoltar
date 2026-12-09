#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
cd "$repo"
bash "$here/replay.sh"
index=formal/solidcore/inv42
python3 -IB "$repo/formal/solidcore/inv-pr3/pr3_reviewed.py" clean 55563156b6 "$index/deps" "$index/Inv42.lean" "$index/solidity-inputs.sha256"
sha256sum --strict -c "$index/solidity-inputs.sha256"
sc=$(cd "${SC:?Use the built SolidCore checkout documented by INV-42}" && pwd)
prefix=$("${LEAN:-lean}" --print-prefix)
lean="$prefix/bin/lean"
export PATH="$prefix/bin:$PATH"
[[ $(git -C "$sc" rev-parse HEAD) == e35dfa436c3855f16a9ed15d251ec5c640dd4399 ]]
unset LEAN_PATH LEAN_SRC_PATH
core_path=$(cd "$sc" && "$prefix/bin/lake" env printenv LEAN_PATH)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export LEAN_PATH="$work:$core_path"
compile() {
    local src=$1
    "$lean" --root="$(dirname "$src")" -DwarningAsError=true -o "$work/$(basename "$src" .lean).olean" "$src"
}
for module in PinnedMaturityBodies PinnedBranchBodies MaturityLeaf MaturityPrefix \
    MaturityMismatch MaturityCollapse MaturityPath MaturitySplit MaturityPersistence \
    MaturityCombined MaturityRetained MaturityReplacement MaturityParentReturn \
    MaturityParentPlacement RetainedRebuild MaturityInitial SplitModel SameModel; do
    compile "$index/deps/$module.lean"
done
compile "$index/Inv42.lean"
compile formal/solidcore/inv03/OperandCaps/Caps.lean
compile "$here/Finality.lean"
compile "$here/QuestionWriter.lean"
"$lean" -DwarningAsError=true -o "$work/IndexWriter.olean" "$here/IndexWriter.lean" > "$work/audit" || { cat "$work/audit"; exit 1; }
"$lean" -DwarningAsError=true -o "$work/WriterHistory.olean" "$here/WriterHistory.lean" >> "$work/audit" || { cat "$work/audit"; exit 1; }
"$lean" -DwarningAsError=true "$here/SavedPrefix.lean" >> "$work/audit" || { cat "$work/audit"; exit 1; }
question=formal/solidcore/inv16
for module in Inv16AncestorModel Inv16Ancestor Inv16AncestorSplit Inv16PathComposition Inv16ValidPops; do
    src="$question/Tree/$module.lean"
    python3 -IB "$repo/formal/solidcore/inv-pr3/pr3_reviewed.py" check 2c761b2609 "$src"
    compile "$src"
done
for src in "$question/Catalogue/Support/Inv16QuestionMapNonzero.lean" \
    solidity/contracts/statoblast/SecurityPoolQuestionMap.sol solidity/contracts/statoblast/SecurityPoolPersistentMap.sol; do
    python3 -IB "$repo/formal/solidcore/inv-pr3/pr3_reviewed.py" check 2c761b2609 "$src"
done
compile "$question/Catalogue/Support/Inv16QuestionMapNonzero.lean"
"$lean" -DwarningAsError=true "$here/QuestionSnapshot.lean" >> "$work/audit" || { cat "$work/audit"; exit 1; }
diff -u "$here/index-axioms.txt" "$work/audit"
cat "$work/audit"
