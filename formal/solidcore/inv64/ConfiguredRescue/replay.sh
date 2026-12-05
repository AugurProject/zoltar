#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
funding="$here/../../inv49/GenesisFunding"
repo=$(git -C "$here" rev-parse --show-toplevel)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
lean=$(realpath "$(command -v "${LEAN:-lean}")")
python3 -IB "$funding/check-external.py" "$@"
bash "$funding/build.sh" "$work"
python3 -IB - "$repo" > "$work/ConfiguredAddresses.lean" <<'PY'
from pathlib import Path
import runpy
import sys
repo = Path(sys.argv[1])
identity = runpy.run_path(str(repo / 'formal/solidcore/inv64/check-genesis-rep.py'))
print('namespace Inv64.ConfiguredRescue')
for label, name in [('token', 'ReputationToken'), ('universe', 'Universe'), ('logger', 'Augur')]:
    print(f"def {label}Digest : Nat := 0x{identity['PINS'][name][1]}")
print(f"def loggerAddress : Nat := {identity['AUGUR']}")
for profile, _, _, _, token, universe in identity['PROFILES']:
    print(f'def {profile}Universe : Nat := {universe}')
    print(f'def {profile}Token : Nat := {token}')
print('end Inv64.ConfiguredRescue')
PY
cp "$here/ConfiguredRescue.lean" "$here/Examples.lean" "$work/"
cd "$work"
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
for module in ConfiguredAddresses ConfiguredRescue; do
  "$lean" -DwarningAsError=true -o "$module.olean" "$module.lean"
done
"$lean" -DwarningAsError=true Examples.lean | tee rescue-axioms.log
diff -u "$here/axioms.txt" rescue-axioms.log
