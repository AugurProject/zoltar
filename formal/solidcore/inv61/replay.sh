#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv61-replay.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

python3 -I -B "$here/bind-source.py" "$repo" > "$work/Inv61Source.lean"
cp "$here/Inv61.lean" "$work/"
(
  cd "$work"
  unset LEAN_SRC_PATH
  export LEAN_PATH="$work"
  "$lean" -DwarningAsError=true -o Inv61Source.olean Inv61Source.lean
  "$lean" -DwarningAsError=true Inv61.lean | tee axioms.log
  python3 -I -B - <<'PY'
from pathlib import Path
import re

expected = {
    "fixed_award",
    "partition_conserves",
    "zero_weight_gets_zero",
    "final_winner",
    "detach_balances",
    "final_removal_drains_fees",
}
allowed = {"propext", "Quot.sound"}
for line in Path("axioms.log").read_text().splitlines():
    match = re.fullmatch(
        r"'Inv61\.([a-z_]+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)",
        line,
    )
    if match is None:
        raise SystemExit(f"Unexpected axiom output: {line}")
    name, axioms = match.groups()
    if name not in expected or (axioms and set(axioms.split(", ")) - allowed):
        raise SystemExit(f"Unexpected axiom report: {line}")
    expected.remove(name)
if expected:
    raise SystemExit(f"Missing axiom reports: {expected}")
PY
)
printf 'INV-61 source binding and proof passed\n'
