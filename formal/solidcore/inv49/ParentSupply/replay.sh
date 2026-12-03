#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_035:-solc-0.8.35}")")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
python3 -IB "$here/bind.py" "$@" > "$work/ParentSupplySource.lean"
# Refresh the inherited binders' compiler-input pins in a temporary layout.
# Their complete path, source, AST, writer and generated arithmetic checks run.
repo=$(git -C "$here" rev-parse --show-toplevel)
export GIT_DIR=$(git -C "$repo" rev-parse --absolute-git-dir)
export GIT_WORK_TREE="$repo"
scope="$work/rebound/formal/solidcore"
mkdir -p "$scope"
cp -R "$here/.." "$scope/inv49"
for parent in inv39 inv64; do ln -s "$repo/formal/solidcore/$parent" "$scope/$parent"; done
ln -s "$repo/solidity" "$work/rebound/solidity"
ln -s "$repo/docs" "$work/rebound/docs"
python3 -IB - "$scope/inv49" <<'PYTHON'
from pathlib import Path
import sys

folder = Path(sys.argv[1])
for path in [folder / 'GenesisFunding/bind.py', folder / 'Admission/bind.py']:
    text = path.read_text()
    pairs = [('007d38df2d340043442fd757e9dc2a3a08d80bff', 'da5ce82203436303f1bc2192694b268b4bac5470')]
    if path.parent.name == 'Admission':
        pairs.append(('b59532a5982ba7f9cf9df96965cfc09aa114aa0e42e84edb622d79e90599b251',
                      '2d98dece5b7eb3b8c403687dbf1532e41e2eae67bbbfa5cb48e60aa8e39099fe'))
    for before, after in pairs:
        if text.count(before) != 1:
            raise SystemExit(f'Inherited proof pin changed in {path}')
        text = text.replace(before, after)
    path.write_text(text)
PYTHON
bash "$scope/inv49/GenesisFunding/build.sh" "$work"
python3 -IB "$scope/inv49/Admission/bind.py" "$work" "$solc"
echo 'import Inv49ChildActivationSource' > "$work/Inv49ActivationSource.lean"
cp "$here"/../{Activation/Activation,ChildActivation/ChildActivation,OpeningState/OpeningState,Admission/Admission}.lean "$work/"
cd "$work"
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
for module in Inv49ChildActivationSource Inv49ActivationSource Activation ChildActivation Inv49OpeningSource OpeningState Admission ParentSupplySource; do
  "$lean" -DwarningAsError=true -o "$module.olean" "$module.lean"
done
for module in ParentSupply Supported; do
  "$lean" -DwarningAsError=true "$here/$module.lean"
done | tee reports
diff -u "$here/axioms.txt" reports
