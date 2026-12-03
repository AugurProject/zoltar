#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_035:-solc-0.8.35}")")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
bash "$here/../GenesisFunding/build.sh" "$work"
python3 -IB "$here/bind.py" "$work" "$solc"
echo 'import Inv49ChildActivationSource' > "$work/Inv49ActivationSource.lean"
cp "$here"/../{Activation/Activation,ChildActivation/ChildActivation,OpeningState/OpeningState}.lean "$here/Admission.lean" "$work/"
{
  echo 'import Admission'
  cat "$here/../GenesisFunding/Examples.lean" "$here/Fixture.lean.inc"
} > "$work/Examples.lean"
cd "$work"
export LEAN_PATH="$work"
unset LEAN_SRC_PATH
for module in Inv49ChildActivationSource Inv49ActivationSource Activation ChildActivation Inv49OpeningSource OpeningState Admission Examples; do
  "$lean" -DwarningAsError=true -o "$module.olean" "$module.lean"
done
"$lean" -DwarningAsError=true "$here/Audit.lean" | tee reports
diff -u "$here/axioms.txt" reports
