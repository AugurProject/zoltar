#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
work=$(mktemp -d /tmp/inv49-genesis.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
bash "$here/build.sh" "$work"
cp "$here/Examples.lean" "$here/Audit.lean" "$work/"
cd "$work"
unset LEAN_SRC_PATH
export LEAN_PATH="$work"
"$lean" -DwarningAsError=true -o Examples.olean Examples.lean
"$lean" -DwarningAsError=true Audit.lean | tee axioms.log
python3 -I -B "$here/audit.py" axioms.log
