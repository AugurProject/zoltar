#!/usr/bin/env bash
set -euo pipefail

scope=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
repo=$(cd "$scope/../../.." && pwd -P)
cd "$repo"

sha256sum --strict -c "$scope/solidity-inputs.sha256"
catalog_digest=2ed4077893e32de7d13d1ad521557a1f9021e9004d5ffbbaa052f6ef97a27430
sed -n '/id="inv-42"/,/<\/details>/p' docs/reference/invariants.html |
  sha256sum --strict -c <(printf '%s  -\n' "$catalog_digest")
printf 'INV-42 Solidity inputs and catalog entry verified\n'

sc=$(cd "${SC:?Set SC to the built SolidCore checkout}" && pwd -P)
prefix=$("${LEAN:-lean}" --print-prefix)
lean="$prefix/bin/lean"
lake="$prefix/bin/lake"
export PATH="$prefix/bin:$PATH"
[[ $("$lean" --githash) == 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9 ]] ||
  { echo 'Expected Lean 4.36.0 at the pinned revision' >&2; exit 1; }
[[ $(git -C "$sc" rev-parse HEAD) == e35dfa436c3855f16a9ed15d251ec5c640dd4399 ]] ||
  { echo 'Unexpected SolidCore revision' >&2; exit 1; }
[[ -f "$sc/.lake/build/lib/lean/SolidCore/Solidity/Checked.olean" ]] ||
  { echo 'Build +SolidCore.Solidity.Checked:olean in SC first' >&2; exit 1; }

unset LEAN_PATH LEAN_SRC_PATH
core_path=$(cd "$sc" && "$lake" env printenv LEAN_PATH)
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
cd "$build"
export LEAN_PATH="$build:$core_path"
lean_check=("$lean" -j1 -D Elab.async=false -DwarningAsError=true)
for module in PinnedMaturityBodies PinnedBranchBodies MaturityLeaf MaturityPrefix \
  MaturityMismatch MaturityCollapse MaturityPath MaturitySplit MaturityPersistence \
  MaturityCombined MaturityRetained MaturityReplacement MaturityParentReturn \
  MaturityParentPlacement RetainedRebuild MaturityInitial SplitModel SameModel; do
  printf 'Checking %s\n' "$module"
  "${lean_check[@]}" --root="$scope/deps" -o "$module.olean" "$scope/deps/$module.lean"
done
"${lean_check[@]}" --root="$scope" "$scope/Inv42.lean"
