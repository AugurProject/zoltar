#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../../../.." && pwd)
lean=$(command -v "${LEAN:-lean}")
solc=$(realpath "$(command -v "${SOLC_035:-solc}")")
solc_oracle=$(realpath "$(command -v "${SOLC_028:-solc-0.8.28}")")
[[ $("$lean" --version) == 'Lean (version 4.28.0,'* ]] || {
  echo 'INV-27 replay requires Lean 4.28.0' >&2
  exit 1
}

python3 -IB "$here/bind_source.py" "$repo/solidity" "$solc" "$solc_oracle"
env -u LEAN_PATH -u LEAN_SRC_PATH "$lean" -DwarningAsError=true "$here/Inv27Current.lean"
echo 'INV-27 checked the funded domain, cache trace, report authorization, capital receipt and ledger reads'
