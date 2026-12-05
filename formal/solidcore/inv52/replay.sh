#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
sc=$(realpath "${SC:?Set SC to a built DarkFlorist/solidity-lean checkout}")
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_035:-solc-0.8.35}")")
baseline=348eed4c77022d0a0bc7350e4575b24e36e26830
source=solidity/contracts/statoblast/SecurityPoolFrozenHistory.sol
scratch=$(realpath "${TMPDIR:-/tmp}")

case "$scratch/" in
  "$repo/"*|"$sc/"*) echo 'TMPDIR must be outside both checkouts' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv52-replay.XXXXXXXX")
printf 'Replay output %s\n' "$work"

lean_version=$("$lean" --version)
solc_version=$("$solc" --version)
[[ $lean_version == 'Lean (version 4.28.0,'* ]]
[[ $solc_version == *'Version: 0.8.35+commit.47b9dedd.'* ]]
test "$(git -C "$sc" rev-parse HEAD)" = c7ac0c7737204e2705d979466b49d6fb3c5f4f4e
(
  cd "$sc"
  sha256sum --check "$here/solidcore.sha256"
  find SolidCore -type f -name '*.lean' -print0 |
    LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1
) > "$work/solidcore.log"
test "$(tail -n1 "$work/solidcore.log")" = 4208210695826da3aff3fee94d85e16c1dc8a8c00bc1b4ffd89b75acca533f7d
(
  cd "$repo"
  python3 -I -B "$here/history-users.py" > "$work/contracts.digest"
  cmp "$here/contracts.digest" "$work/contracts.digest"
  cut -c67- "$here/history-users.sha256" > "$work/history-users.txt"
  cmp "$here/history-users.txt" "$work/history-users.txt"
  sha256sum --check "$here/history-users.sha256"
  sha256sum --check "$here/solidity.sha256"
  git cat-file blob "$baseline:$source" > "$work/SecurityPoolFrozenHistory.sol"
  cmp "$source" "$work/SecurityPoolFrozenHistory.sol"
)

unset LEAN_PATH LEAN_SRC_PATH
export LEAN_PATH="$work:$sc/.lake/build/lib/lean"
test -f "$sc/.lake/build/lib/lean/SolidCore/Solidity/Checked.olean"
python3 -I -B - "$sc/lake-manifest.json" > "$work/packages.tsv" <<'PY'
import json
import sys
from pathlib import Path

for package in json.loads(Path(sys.argv[1]).read_text())['packages']:
    print(package['name'].strip('«»'), package['rev'], sep='\t')
PY
while IFS=$'\t' read -r name revision; do
  package="$sc/.lake/packages/$name"
  test "$(git -C "$package" rev-parse HEAD)" = "$revision"
  LEAN_PATH="$LEAN_PATH:$package/.lake/build/lib/lean"
done < "$work/packages.tsv"

cd "$work"
python3 -I -B "$here/import-source.py" "$repo" "$sc" "$solc" < SecurityPoolFrozenHistory.sol
cp "$here"/Inv52*.lean .
for module in Inv52Input Inv52ProbeInput Inv52 Inv52Source Inv52Probe; do
  "$lean" -j1 -DwarningAsError=true -o "$module.olean" "$module.lean" | tee "$module.log"
done
python3 -I -B - <<'PY'
import re
from pathlib import Path

expected = {
    'Inv52.allocation', 'Inv52.append_valid', 'Inv52.ceiling_total',
    'Inv52.append_preserves_ceiling', 'Inv52.sibling_branches', 'Inv52.catalogue',
    'Inv52.Source.pinned_source',
}
allowed = {'propext', 'Classical.choice', 'Quot.sound'}
for log in ('Inv52.log', 'Inv52Source.log'):
    for line in Path(log).read_text().splitlines():
        if match := re.fullmatch(r"'([^']+)' depends on axioms: \[(.*)\]", line):
            name, axioms = match.groups()
            assert set(axioms.split(', ')) <= allowed, line
        elif match := re.fullmatch(r"'([^']+)' does not depend on any axioms", line):
            name = match[1]
        else:
            raise SystemExit(f'Unexpected audit output: {line}')
        expected.remove(name)
assert not expected, f'Missing axiom reports: {expected}'
PY
printf 'INV-52 source correspondence and proof checks passed\n'
