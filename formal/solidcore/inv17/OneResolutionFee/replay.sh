#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(realpath "$(command -v "${LEAN:?Set LEAN to the cached Lean executable}")")
solc=$(realpath "$(command -v "${SOLC:?Set SOLC to the cached solc executable}")")
[[ $("$lean" --githash) == 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9 ]] ||
  { echo 'Expected Lean 4.36.0 at the pinned revision' >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
python3 -I -B "$here/bind.py" "$repo" "$solc" > PinnedProjection.lean
cat PinnedProjection.lean
"$lean" -DwarningAsError=true -o PinnedProjection.olean PinnedProjection.lean
"$lean" -DwarningAsError=true --root="$here" "$here/OneResolutionFee.lean" | tee axioms.log
python3 - "$here/OneResolutionFee.lean" <<'PYTHON'
import re
import sys
from pathlib import Path

reports = Path('axioms.log').read_text()
for name in re.findall(r'^#print axioms (\S+)$', Path(sys.argv[1]).read_text(), re.M):
    report = re.search(rf"^'{re.escape(name)}' depends on axioms: \[([^\]]*)\]$", reports, re.M)
    if not report or set(report[1].split(', ')) - {'propext', 'Classical.choice', 'Quot.sound'}:
        sys.exit(f'Missing or unexpected axiom report for {name}')
PYTHON
