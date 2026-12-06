#!/bin/sh
set -eu

package=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
inv16=$(dirname "$package")
storage="$inv16/SetterStorage"
trace="$inv16/SetterTrace"
cd "$package/../../../.."

lean=${LEAN:-lean}
solc=${SOLC:-solc}
: "${INV16_SHARED_IMPORTS:?Set to the checked SolidCore Keccak and transitive import directories}"

case "$("$lean" --version)" in
  'Lean (version 4.36.0,'*) ;;
  *) echo 'INV-16 FirstFixExecution requires Lean 4.36.0' >&2; exit 1 ;;
esac
build=$(mktemp -d "${TMPDIR:-/tmp}/inv16-first-fix-execution.XXXXXXXX")
trap 'rm -rf -- "$build"' 0
trap 'exit 1' HUP INT TERM
catalogue="$build/catalogue"
INV16_CATALOGUE_OUTPUT="$catalogue" sh "$inv16/Catalogue/check.sh"
export PYTHONDONTWRITEBYTECODE=1

PYTHONPATH="$inv16/Getter" python3 "$storage/bind_setter.py" "$solc" "$build/Inv16GetterLayout.lean"
python3 "$inv16/Catalogue/bind_sources.py" "$build/profile.json"
python3 "$inv16/CoordinatorStorage/bind_current.py" "$solc" "$build/profile.json" "$build"
cmp "$build/Inv16GetterLayout.lean" "$catalogue/Inv16GetterLayout.lean"
cmp "$build/Inv16CoordinatorStorageLayout.lean" \
  "$catalogue/Inv16CoordinatorStorageLayout.lean"

if rg -n '\b(sorry|admit|axiom|unsafe|native_decide)\b' \
    "$storage/Inv16SetterStorage.lean" "$trace/Inv16SetterTrace.lean" \
    "$package/Inv16FirstFixExecution.lean" "$package/Examples.lean"; then
  exit 1
fi

export LEAN_PATH="$build:$catalogue:$INV16_SHARED_IMPORTS"
compile() {
  src=$1
  module=$(basename "$src" .lean)
  "$lean" --root="$(dirname "$src")" -o "$build/$module.olean" "$src" >> "$build/proofs.log" 2>&1 || {
    cat "$build/proofs.log"
    exit 1
  }
}
compile "$storage/Inv16SetterStorage.lean"
compile "$trace/Inv16SetterTrace.lean"
compile "$package/Inv16FirstFixExecution.lean"
compile "$package/Examples.lean"
cat "$build/proofs.log"
python3 - "$build/proofs.log" <<'PY'
from pathlib import Path
import re
import sys

log = Path(sys.argv[1]).read_text()
allowed = {'propext', 'Classical.choice', 'Quot.sound'}
expected = {
    'Inv16FreshRoot.SetterStorage.' + name for name in (
        'applyEffectsOf', 'postRepresentation', 'assignmentPreserves',
        'retainedRead', 'retainedBranch', 'firstFix',
    )
} | {'Inv16FreshRoot.SetterTrace.' + name for name in ('certificate', 'postRepresentation', 'firstFix')}
expected |= {
    'Inv16FreshRoot.FirstFixExecution.' + name
    for name in ('run_refines', 'control', 'childPacked', 'correspondence')
}
pattern = r"^'([^']+)' (?:depends on axioms:\s*\[([^\]]*)\]|does not depend on any axioms)$"
for name, body in re.findall(pattern, log, re.MULTILINE):
    unexpected = {item.strip() for item in body.split(',') if item.strip()} - allowed
    if unexpected or name not in expected:
        sys.exit(f'Unexpected theorem or axioms for {name}: {sorted(unexpected)}')
    expected.remove(name)
if expected:
    sys.exit(f'Missing axiom reports: {sorted(expected)}')
PY
