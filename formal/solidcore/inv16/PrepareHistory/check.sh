#!/bin/sh
set -eu

package=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
inv16=$(dirname "$package")
cd "$package/../../../.."

lean=${LEAN:-lean}
solc=${SOLC:-solc}
: "${INV16_SHARED_IMPORTS:?Set to the checked SolidCore and EvmYul import directories}"
build=$(mktemp -d "${TMPDIR:-/tmp}/inv16-prepare-history.XXXXXXXX")
trap 'rm -rf -- "$build"' 0
trap 'exit 1' HUP INT TERM
export PYTHONDONTWRITEBYTECODE=1

python3 -IB formal/solidcore/inv-pr3/pr3_reviewed.py pins "$package/sources.sha256"
catalogue="$build/catalogue"
INV16_CATALOGUE_OUTPUT="$catalogue" sh "$inv16/Catalogue/check.sh"
python3 "$package/bind_cut.py" "$solc" "$catalogue/profile.json"
PYTHONPATH="$inv16/Getter" python3 "$inv16/SetterStorage/bind_setter.py" "$solc" "$build/checked-layout.lean"
cmp "$build/checked-layout.lean" "$catalogue/Inv16GetterLayout.lean"

export LEAN_PATH="$build:$catalogue:$INV16_SHARED_IMPORTS"
for source in "$inv16/SetterStorage/Inv16SetterStorage.lean" \
    "$inv16/SetterTrace/Inv16SetterTrace.lean" \
    "$inv16/FirstFixExecution/Inv16FirstFixExecution.lean" \
    "$inv16/FirstFixExecution/Examples.lean" \
    "$package/Inv16PrepareHistory.lean" "$package/PrepareHistoryExamples.lean"; do
  if rg -n '\b(sorry|admit|axiom|unsafe|native_decide)\b' "$source"; then
    exit 1
  fi
  "$lean" --root="$(dirname "$source")" -DwarningAsError=true \
    -o "$build/$(basename "$source" .lean).olean" "$source" >> "$build/history.log" 2>&1 || {
      cat "$build/history.log"
      exit 1
    }
done

cat "$build/history.log"
python3 - "$build/history.log" <<'PY'
from pathlib import Path
import re
import sys

log = Path(sys.argv[1]).read_text()
allowed = {'propext', 'Classical.choice', 'Quot.sound'}
for body in re.findall(r'depends on axioms:\s*\[([^\]]*)\]', log):
    unexpected = {name.strip() for name in body.split(',')} - allowed
    if unexpected:
        sys.exit(f'Unexpected axioms: {", ".join(sorted(unexpected))}')
for name in (
    'FreshCut.native_resolution', 'frame_of_words', 'fresh_execution', 'reuse_returns',
    'tail_sound', 'committed_sound', 'first_read', 'retained_read', 'preserves_first',
    'siblings', 'invalid_and_absent',
):
    if not re.search(rf"^'Inv16FreshRoot\.PrepareHistory\.{re.escape(name)}' (?:depends|does not depend)", log, re.M):
        sys.exit(f'Missing axiom report for {name}')
PY
