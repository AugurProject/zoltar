#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean_prefix=$("${LEAN:-lean}" --print-prefix)
lean="$lean_prefix/bin/lean"
solc=$(realpath "$(command -v "${SOLC_039:-solc-0.8.39}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv67-public-run.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

python3 -I -B "$here/bind-source.py" "$repo" "$solc" > "$work/Inv66Source.lean"

(
  cd "$work"
  unset LEAN_SRC_PATH
  export LEAN_PATH="$work"
  proof_root="$here/.."
  mkdir Portfolio PublicRun
  "$lean" -DwarningAsError=true -o Inv66Source.olean Inv66Source.lean
  "$lean" -DwarningAsError=true --root="$here/../../inv66" -o Inv66.olean "$here/../../inv66/Inv66.lean" > dependencies.log
  for module in Inv67 Portfolio/Model Portfolio/Proof; do
    "$lean" -DwarningAsError=true --root="$proof_root" -o "$module.olean" "$proof_root/$module.lean" >> dependencies.log
  done
  "$lean" -DwarningAsError=true --root="$proof_root" -o PublicRun/Correspondence.olean "$here/Correspondence.lean" | tee axioms.log
  "$lean" -DwarningAsError=true --root="$proof_root" "$here/Examples.lean" | tee -a axioms.log

  python3 -I -B - <<'PY'
import re
from pathlib import Path

expected = {
    'Inv67.PublicRun.' + name for name in (
        'Balances.split_held', 'Balances.merge_held', 'Step.keeps_clock',
        'Step.toPortfolio', 'History.toPortfolio', 'History.common_clock',
        'Snapshot.quoteSum_eq', 'suffix_allowance', 'deposits_only',
        'positive_redemption_without_suffix_deposits',
    )
}
allowed = {'propext', 'Classical.choice', 'Quot.sound'}
for line in Path('axioms.log').read_text().splitlines():
    match = re.fullmatch(r"'([^']+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
    if not match:
        raise SystemExit(f'Unexpected Lean output: {line}')
    name, axioms = match.groups()
    if name not in expected or (axioms and set(axioms.split(', ')) - allowed):
        raise SystemExit(f'Unexpected axiom report: {line}')
    expected.remove(name)
if expected:
    raise SystemExit(f'Missing axiom reports: {sorted(expected)}')
PY
)
printf 'INV-67 public ordinary history source bindings and Lean proofs passed\n'
