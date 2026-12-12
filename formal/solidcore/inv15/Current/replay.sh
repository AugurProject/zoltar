#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
lean=${LEAN:-/tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean}
solc=${SOLC:-/tmp/zoltar-solc-0.8.39}
[[ $("$lean" --version) == "Lean (version 4.36.0,"* ]]
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export LEAN_PATH="$work"

python3 -B check.py "$solc" "$work/SourceConstants.lean"
"$lean" --root="$work" -o "$work/SourceConstants.olean" "$work/SourceConstants.lean"
"$lean" -DwarningAsError=true -o "$work/Clock.olean" Clock.lean
"$lean" -DwarningAsError=true -o "$work/Reporting.olean" Reporting.lean
"$lean" -DwarningAsError=true Fixtures.lean > "$work/axioms.log" || {
    cat "$work/axioms.log"
    exit 1
}
"$lean" -DwarningAsError=true Witnesses.lean >> "$work/axioms.log" || {
    cat "$work/axioms.log"
    exit 1
}
cat "$work/axioms.log"
if grep -Ev "^'[^']+' (does not depend on any axioms|depends on axioms: \[(propext|Classical.choice|Quot.sound)(, (propext|Classical.choice|Quot.sound))*\])$" "$work/axioms.log"; then
    echo "Unexpected Lean axiom audit output" >&2
    exit 1
fi
