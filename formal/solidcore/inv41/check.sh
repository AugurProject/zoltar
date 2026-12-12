#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../../.." && pwd)
: "${SC:?Set SC to the already built SolidCore checkout}"
: "${INV52_CACHE:?Set INV52_CACHE to a successful INV-52 replay directory}"
sc=$(cd "$SC" && pwd)
cache=$(cd "$INV52_CACHE" && pwd)
lean=${LEAN:-lean}
case "$("$lean" --version)" in
  'Lean (version 4.36.0,'*) ;;
  *) echo 'INV-41 requires Lean 4.36.0' >&2; exit 1 ;;
esac
work=$(mktemp -d "${TMPDIR:-/tmp}/inv41.XXXXXXXX")
trap 'rm -rf "$work"' EXIT

cd "$repo"
sha256sum --check "$here/sources.sha256"
cmp formal/solidcore/inv52/Inv52.lean "$cache/Inv52.lean"
cmp formal/solidcore/inv52/Inv52Source.lean "$cache/Inv52Source.lean"
cmp solidity/contracts/statoblast/SecurityPoolFrozenHistory.sol "$cache/SecurityPoolFrozenHistory.sol"
(
  cd "$cache"
  sha256sum --check <<'EOF'
0a6b2483bcd600d2f0c70e4ceac89a9620fbed9133fffb0973baa100ec091b14  Inv52Input.lean
761664e3e47ffd5e895ed929f83dc976a59c47fe9d49f0d6fa99ff5fe3da25d0  Inv52Profile.lean
EOF
)

unset LEAN_PATH LEAN_SRC_PATH
dependencies=$(cd "$sc" && lake env printenv LEAN_PATH)
export LEAN_PATH="$work:$dependencies"

compile() {
  local source=$1 module
  module=$(basename "$source" .lean)
  # Lean 4.36 requires the input file to lie under --root (default: the current directory).
  "$lean" --root="$(dirname "$source")" -j1 -DwarningAsError=true -o "$work/$module.olean" "$source" |
    tee "$work/$module.log"
}

compile "$cache/Inv52Input.lean"
# The historical INV-52 replay mode's profile: pragma 0.8.35, no 0.8.39 analysis.
compile "$cache/Inv52Profile.lean"
for module in Inv52 Inv52Source; do
  compile "$repo/formal/solidcore/inv52/$module.lean"
done
for module in Inv41Bounds Inv41Ceiling Inv41Floor Inv41Agreement Inv41Source; do
  compile "$here/$module.lean"
done
for module in Inv16AncestorModel Inv16Ancestor Inv16AncestorSplit Inv16PathComposition Inv16ValidPops Inv16PathBound Inv16Preservation Inv16Tree; do
  compile "$repo/formal/solidcore/inv16/Tree/$module.lean"
done
for module in Inv41StorageRoot Inv41PatriciaWrite Inv41FrozenWrite Inv41Writers; do
  compile "$here/Writers/$module.lean"
done

python3 -I -B - "$work" <<'PY'
import re
import sys
from pathlib import Path

expected = {
    'Inv52.allocation', 'Inv52.append_valid', 'Inv52.ceiling_total',
    'Inv52.append_preserves_ceiling', 'Inv52.sibling_branches', 'Inv52.catalogue',
    'Inv41.empty_snapshot', 'Inv41.StorageRoot.frame', 'Inv41.Retained.frame',
    'Inv41.frozen_append', 'Inv41.TimestampWrite.establishes_history',
    'Inv41.sibling_writes', 'Inv41.lookup_bounds_after_write',
    'Inv41.lookup_bounds', 'Inv41.exact_key', 'Inv41.ordered_neighbors',
    'Inv41.exact_records', 'Inv41.neighboring_records', 'Inv41.outside_range',
    'Inv41.mask_is_zero', 'Inv52.Source.pinned_source',
}
allowed = {'propext', 'Classical.choice', 'Quot.sound'}
for module in ('Inv52', 'Inv41Agreement', 'Inv41Source', 'Inv41Writers'):
    log = Path(sys.argv[1]) / (module + '.log')
    for line in log.read_text().splitlines():
        if match := re.fullmatch(r"'([^']+)' depends on axioms: \[(.*)\]", line):
            name, axioms = match.groups()
            if set(axioms.split(', ')) - allowed:
                raise SystemExit(f'Unexpected axioms: {line}')
        elif match := re.fullmatch(r"'([^']+)' does not depend on any axioms", line):
            name = match[1]
        else:
            raise SystemExit(f'Unexpected audit output: {line}')
        if name not in expected:
            raise SystemExit(f'Unexpected audit theorem: {name}')
        expected.remove(name)
if expected:
    raise SystemExit(f'Missing axiom reports: {sorted(expected)}')
PY

printf 'INV-41 lookup and writer proof checks passed\n'
