#!/bin/sh
set -eu

package=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
inv16=$(dirname "$package")
cd "$package/../../../.."

lean=${LEAN:-lean}
solc=${SOLC:-solc}
: "${INV16_CATALOGUE_CACHE:?Set to the checked Catalogue object directory, including generated layout sources}"
: "${INV16_SHARED_IMPORTS:?Set to the checked SolidCore Keccak and transitive import directories}"

case "$("$lean" --version)" in
  'Lean (version 4.36.0,'*) ;;
  *) echo 'INV-16 SetterStorage requires Lean 4.36.0' >&2; exit 1 ;;
esac
test -f "$INV16_CATALOGUE_CACHE/Inv16Catalogue.olean"
build=$(mktemp -d "${TMPDIR:-/tmp}/inv16-setter-check.XXXXXXXX")
trap 'rm -rf -- "$build"' 0
trap 'exit 1' HUP INT TERM
export PYTHONDONTWRITEBYTECODE=1

PYTHONPATH="$inv16/Getter" python3 "$package/bind_setter.py" "$solc" "$build/Inv16GetterLayout.lean"
python3 "$inv16/Catalogue/bind_sources.py" "$build/profile.json"
python3 "$inv16/CoordinatorStorage/bind_current.py" "$solc" "$build/profile.json" "$build"
cmp "$build/Inv16GetterLayout.lean" "$INV16_CATALOGUE_CACHE/Inv16GetterLayout.lean"
cmp "$build/Inv16CoordinatorStorageLayout.lean"   "$INV16_CATALOGUE_CACHE/Inv16CoordinatorStorageLayout.lean"

if rg -n '\b(sorry|admit|axiom|unsafe|native_decide)\b' "$package/Inv16SetterStorage.lean"; then
  exit 1
fi

export LEAN_PATH="$INV16_CATALOGUE_CACHE:$INV16_SHARED_IMPORTS"
"$lean" --root="$package" -o "$build/Inv16SetterStorage.olean" \
  "$package/Inv16SetterStorage.lean" > "$build/proofs.log" 2>&1 || {
  cat "$build/proofs.log"
  exit 1
}
cat "$build/proofs.log"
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
