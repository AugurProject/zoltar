#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
baseline=a533afbe2ca55d4e83e86bbcfde5d0673ed718b9
lean=$(realpath "$(command -v "${LEAN:-lean}")")
solc=$(realpath "$(command -v "${SOLC_035:-solc-0.8.35}")")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]
(cd "$repo" && python3 -IB formal/solidcore/inv-pr3/pr3_reviewed.py clean "$baseline" solidity/contracts \
  formal/solidcore/inv66/bind-source.py formal/solidcore/inv67/{Passive/bind,PublicQuote/bind-source}.py)
python3 -IB "$here/../Passive/bind.py" "$repo" "$solc" >/dev/null
out=$(mktemp)
trap 'rm -f -- "$out"' EXIT
"$lean" -DwarningAsError=true "$here/Origin.lean" | tee "$out"
diff -u "$here/axioms.txt" "$out"
