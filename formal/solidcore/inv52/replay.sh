#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
sc=$(realpath "${SC:?Set SC to a built DarkFlorist/solidity-lean checkout}")
lean=$(realpath "$(command -v "${LEAN:-lean}")")
# solc 0.8.39 replays main (4e35331bcc) under the main compiler profile; solc 0.8.35
# replays the historical snapshot. Each mode has its own audited pins.
solc=$(realpath "$(command -v "${SOLC:-${SOLC_035:-solc-0.8.35}}")")
source=solidity/contracts/statoblast/SecurityPoolFrozenHistory.sol
scratch=$(realpath "${TMPDIR:-/tmp}")

case "$scratch/" in
  "$repo/"*|"$sc/"*) echo 'TMPDIR must be outside both checkouts' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv52-replay.XXXXXXXX")
printf 'Replay output %s\n' "$work"

lean_version=$("$lean" --version)
solc_version=$("$solc" --version)
[[ $lean_version == 'Lean (version 4.36.0,'* ]]
if [[ $solc_version == *'Version: 0.8.39+commit.ce47f2c8.'* ]]; then
  baseline=4e35331bccf864d51559617cd82986ab517b20bc
  pins=-main
elif [[ $solc_version == *'Version: 0.8.35+commit.47b9dedd.'* ]]; then
  baseline=348eed4c77022d0a0bc7350e4575b24e36e26830
  pins=
else
  echo 'Use solc 0.8.39 for main or 0.8.35 for the historical snapshot' >&2
  exit 1
fi
test "$(git -C "$sc" rev-parse HEAD)" = e35dfa436c3855f16a9ed15d251ec5c640dd4399
(
  cd "$sc"
  sha256sum --check "$here/solidcore.sha256"
  find SolidCore -type f -name '*.lean' -print0 |
    LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1
) > "$work/solidcore.log"
test "$(tail -n1 "$work/solidcore.log")" = 1da298306f93e0acab1734f9215ae6af154ed85ed6b10a42e2ce0c07eb3162ff
(
  cd "$repo"
  python3 -I -B "$here/history-users.py" > "$work/contracts.digest"
  cmp "$here/contracts$pins.digest" "$work/contracts.digest"
  cut -c67- "$here/history-users$pins.sha256" > "$work/history-users.txt"
  cmp "$here/history-users$pins.txt" "$work/history-users.txt"
  sha256sum --check "$here/history-users$pins.sha256"
  sha256sum --check "$here/solidity$pins.sha256"
  # Both modes run the current checker, which analyzes either profile.
  sha256sum --check "$here/checker.sha256"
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
for module in Inv52Profile Inv52Input Inv52ProbeInput Inv52 Inv52Source Inv52Probe; do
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
