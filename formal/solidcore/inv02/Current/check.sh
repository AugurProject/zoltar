#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
lean=$(command -v "${LEAN:-lean}")
lean=$("$lean" --print-prefix)/bin/lean
solc=$(realpath "$(command -v "${SOLC_039:-solc}")")
anvil=$(command -v "${ANVIL:-anvil}" || realpath "$repo/node_modules/.bin/anvil")
[[ $("$lean" --version) == 'Lean (version 4.36.0,'* ]]

scratch=$(realpath "${TMPDIR:-/tmp}")
case "$scratch/" in
  "$repo/"*) echo 'TMPDIR must be outside the repository' >&2; exit 1 ;;
esac
work=$(mktemp -d "$scratch/inv02-current.XXXXXXXX")
cleanup() {
  if [[ -n ${anvil_pid:-} ]]; then
    kill "$anvil_pid" 2>/dev/null || true
    wait "$anvil_pid" 2>/dev/null || true
  fi
  rm -rf -- "$work"
}
trap cleanup EXIT

cp "$here/../Inv02Grid.lean" "$here/GridPrice.lean" "$work/"
(
  cd "$work"
  unset LEAN_SRC_PATH
  export LEAN_PATH="$work"
  "$lean" -DwarningAsError=true -o Inv02Grid.olean Inv02Grid.lean
  "$lean" -DwarningAsError=true -o GridPrice.olean GridPrice.lean
)

"$anvil" --host 127.0.0.1 --port 0 --hardfork osaka --color never >"$work/anvil.log" 2>&1 &
anvil_pid=$!
endpoint=
for ((attempt=0; attempt<100; attempt++)); do
  endpoint=$(sed -n 's/^Listening on \(127\.0\.0\.1:[0-9][0-9]*\)$/\1/p' "$work/anvil.log")
  [[ -n "$endpoint" ]] && break
  kill -0 "$anvil_pid" 2>/dev/null || break
  sleep 0.1
done
if [[ -z "$endpoint" ]]; then
  cat "$work/anvil.log" >&2
  exit 1
fi
python3 -IB "$here/check.py" "$repo/solidity" "$solc" "http://$endpoint" "$work/CapBinding.lean"
LEAN_PATH="$work" "$lean" -DwarningAsError=true "$work/CapBinding.lean"
