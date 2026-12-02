#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../../../.." && pwd)
: "${SC:?Set SC to the built patched SolidCore checkout}"
sc=$(cd "$SC" && pwd)
lean=${LEAN:-lean}
solc=${SOLC_035:-solc-0.8.35}
[[ $("$lean" --version) == 'Lean (version 4.28.0,'* ]]
[[ $("$solc" --version) == *'Version: 0.8.35+commit.47b9dedd.'* ]]
test "$(git -C "$sc" rev-parse HEAD)" = 6f899b80263ba63aa69b46aed4907c9e37e0b06e
solidcore_digest=$(
  cd "$sc"
  find SolidCore -type f -name '*.lean' -print0 |
    LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1
)
test "$solidcore_digest" = 4208210695826da3aff3fee94d85e16c1dc8a8c00bc1b4ffd89b75acca533f7d

work=$(mktemp -d "${TMPDIR:-/tmp}/inv41-floor.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$repo"
sha256sum --check "$here/sources.sha256"
proof="$repo/formal/solidcore"
python3 -I -B "$proof/inv16/Getter/bind.py" "$solc" "$work/Inv16GetterLayout.lean"

unset LEAN_PATH LEAN_SRC_PATH
dependencies=$(cd "$sc" && lake env printenv LEAN_PATH)
export LEAN_PATH="$work:$dependencies"

compile() {
  local source=$1 module
  module=$(basename "$source" .lean)
  "$lean" --root="$(dirname "$source")" -j1 -DwarningAsError=true -o "$work/$module.olean" "$source" | tee "$work/$module.log"
}
compile "$proof/inv52/Inv52.lean"
for module in Inv41Bounds Inv41Ceiling Inv41Floor Inv41Agreement; do
  compile "$proof/inv41/$module.lean"
done
for module in Inv16AncestorModel Inv16Ancestor Inv16AncestorSplit Inv16PathComposition Inv16ValidPops Inv16PathBound Inv16Preservation Inv16Tree; do
  compile "$proof/inv41/Writers/Patricia/$module.lean"
done
compile "$proof/inv16/Catalogue/Support/Inv16QuestionMapNonzero.lean"
compile "$work/Inv16GetterLayout.lean"
compile "$proof/inv16/Getter/Inv16Getter.lean"
for module in Inv41StorageRoot Inv41PatriciaWrite Inv41FrozenWrite Inv41Writers; do
  compile "$proof/inv41/Writers/$module.lean"
done
compile "$here/FloorLog2.lean"
compile "$here/Inv41FloorRead.lean"

python3 -I -B - "$work" <<'PY'
from pathlib import Path
import re
import sys

expected = {'Inv41.FloorRead.sourceLog2_eq', 'Inv41.FloorRead.packed_floorLookup', 'Inv41.FloorRead.retained_floor'}
allowed = {'propext', 'Classical.choice', 'Quot.sound'}
for module in ('FloorLog2', 'Inv41FloorRead'):
    for line in (Path(sys.argv[1]) / (module + '.log')).read_text().splitlines():
        match = re.fullmatch(r"'([^']+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
        if not match or match[1] not in expected or set((match[2] or '').split(', ')) - allowed - {''}:
            raise SystemExit(f'Unexpected audit output: {line}')
        expected.remove(match[1])
if expected:
    raise SystemExit(f'Missing axiom reports: {sorted(expected)}')
PY

printf 'INV-41 packed floor read proof checks passed\n'
