#!/bin/sh
set -eu

package=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
inv16=$(dirname "$package")
cd "$package/../../../.."

lean=${LEAN:-lean}
solc=${SOLC:-solc}
: "${INV16_SHARED_IMPORTS:?Set this to absolute Lean import directories for SolidCore Keccak and its shared dependencies}"
case "$("$lean" --version)" in
  'Lean (version 4.36.0,'*) ;;
  *) echo 'INV-16 Catalogue requires Lean 4.36.0' >&2; exit 1 ;;
esac

if [ -n "${INV16_CATALOGUE_OUTPUT:-}" ]; then
  mkdir -- "$INV16_CATALOGUE_OUTPUT"
  build=$(CDPATH= cd -- "$INV16_CATALOGUE_OUTPUT" && pwd)
else
  build=$(mktemp -d "${TMPDIR:-/tmp}/inv16-catalogue.XXXXXXXX")
  trap 'rm -rf -- "$build"' 0
fi
trap 'exit 1' HUP INT TERM
export PYTHONDONTWRITEBYTECODE=1
export LEAN_PATH="$build:$INV16_SHARED_IMPORTS"

sha256sum -c "$inv16/Tree/sources.sha256"
python3 "$package/bind_sources.py" "$build/profile.json"
python3 "$inv16/Getter/bind.py" "$solc" "$build/Inv16GetterLayout.lean"
python3 "$inv16/CoordinatorStorage/bind_current.py" "$solc" "$build/profile.json" "$build"

compile() {
  for src in "$@"; do
    module=$(basename "$src" .lean)
    "$lean" --root="$(dirname "$src")" -DwarningAsError=true \
      -o "$build/$module.olean" "$src" >> "$build/proofs.log" 2>&1 || {
      cat "$build/proofs.log"
      exit 1
    }
  done
}

for module in Inv16AncestorModel Inv16Ancestor Inv16AncestorSplit Inv16PathComposition \
    Inv16ValidPops Inv16PathBound Inv16Preservation Inv16Tree; do
  compile "$inv16/Tree/$module.lean"
done
compile "$package/Support/Inv16QuestionMapNonzero.lean" \
  "$package/Support/SourceSlice.lean" "$package/Support/FixedInvalid.lean" \
  "$package/Support/AlreadyFixed.lean" "$package/Support/FirstWrite.lean" \
  "$package/Support/Inv16CoordinatorEdges.lean" \
  "$inv16/Coordinator/Inv16Coordinator.lean" \
  "$inv16/Lineage/Inv16LineageHistory.lean" "$inv16/Lineage/Inv16Lineage.lean" \
  "$inv16/Composition/Inv16Composition.lean" \
  "$build/Inv16GetterLayout.lean" "$inv16/Getter/Inv16Getter.lean" \
  "$inv16/Readback/Inv16Readback.lean" "$build/Inv16CoordinatorStorageLayout.lean" \
  "$inv16/CoordinatorStorage/Inv16CoordinatorStorage.lean" "$package/Inv16Catalogue.lean"

cat "$build/proofs.log"
# Reject unexpected axioms in every audit emitted by the rebuilt closure.
python3 - "$build/proofs.log" <<'PY'
from pathlib import Path
import re
import sys

log = Path(sys.argv[1]).read_text()
allowed = {'propext', 'Classical.choice', 'Quot.sound'}
for body in re.findall(r'depends on axioms:\s*\[([^]]*)\]', log):
    unexpected = {name.strip() for name in body.split(',')} - allowed
    if unexpected:
        sys.exit(f'Unexpected axioms: {", ".join(sorted(unexpected))}')
PY
