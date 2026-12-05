#!/bin/sh
set -eu

package=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
inv16=$(dirname "$package")
cd "$package/../../../.."
lean=${LEAN:-lean}
case "$("$lean" --version)" in
  'Lean (version 4.28.0,'*) ;;
  *) echo 'SourceLineage requires Lean 4.28.0' >&2; exit 1 ;;
esac

baseline=7e62bf553e27b020692a3a5b51bce68d1aa755bd
build=$(mktemp -d "${TMPDIR:-/tmp}/inv16-source-lineage.XXXXXXXX")
trap 'rm -rf -- "$build"' 0
trap 'exit 1' HUP INT TERM
export LEAN_PATH="$build"

check_source() {
  git cat-file blob "$baseline:$1" > "$build/baseline-source"
  cmp "$build/baseline-source" "$1" || {
    echo "Source differs from $baseline: $1" >&2
    exit 1
  }
}

while IFS= read -r path; do
  check_source "$path"
done < "$package/sources.txt"

compile() {
  case "$1" in
    "$package"/*) ;;
    *) check_source "${1#"$PWD"/}" ;;
  esac
  module=$(basename "$1" .lean)
  "$lean" --root="$(dirname "$1")" -DwarningAsError=true \
    -o "$build/$module.olean" "$1" > "$build/$module.log" 2>&1 || {
    cat "$build/$module.log"
    exit 1
  }
}

for module in Inv16AncestorModel Inv16Ancestor Inv16AncestorSplit Inv16PathComposition \
    Inv16ValidPops Inv16PathBound Inv16Preservation Inv16Tree; do
  compile "$inv16/Tree/$module.lean"
done
for module in Inv16QuestionMapNonzero SourceSlice FixedInvalid AlreadyFixed FirstWrite Inv16CoordinatorEdges; do
  compile "$inv16/Catalogue/Support/$module.lean"
done
compile "$inv16/Coordinator/Inv16Coordinator.lean"
compile "$inv16/Lineage/Inv16LineageHistory.lean"
compile "$package/Inv16SourceLineage.lean"
cat "$build/Inv16SourceLineage.log"

python3 - "$build" <<'PY'
from pathlib import Path
import re
import sys

allowed = {"propext", "Classical.choice", "Quot.sound"}
build = Path(sys.argv[1])
reports = (build / "Inv16SourceLineage.log").read_text()
names = re.findall(r"'Inv16FreshRoot\.SourceLineage\.([^']+)' (?:depends|does not depend)", reports)
required = {"Get.read", "Walk.total", "Ancestry.native", "siblings", "Committed.sound",
            "Committed.setNonzero", "first_ancestor", "public_get", "later_fork", "coordinator_decode",
            "invalid_and_absent"}
if sorted(names) != sorted(required):
    sys.exit(f"Unexpected axiom reports: {names}")
for log in build.glob("*.log"):
    for body in re.findall(r"depends on axioms:\s*\[([^]]*)\]", log.read_text()):
        unexpected = {name.strip() for name in body.split(",") if name.strip()} - allowed
        if unexpected:
            sys.exit(f"{log.name}: unexpected axioms {sorted(unexpected)}")
PY
