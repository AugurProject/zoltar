#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
pin=521ff4b25d7ba119e2ae18e10ac50df3a1358db7
parent=formal/solidcore/inv43
lean_bin=$(realpath -s "$(command -v "${LEAN:-lean}")")
sc_source=$(realpath "${SC:?Set SC to the SolidCore Git checkout}")
sc_build=$(realpath "${SC_BUILD:-$sc_source/.lake}")
sc_pin=6f899b80263ba63aa69b46aed4907c9e37e0b06e
export LEAN="$lean_bin"
export LEAN_NUM_THREADS=1
unset LEAN_PATH LEAN_SRC_PATH
ulimit -c 0

tmp=$(realpath "${TMPDIR:-/tmp}")
for input in "$repo" "$sc_source" "$sc_build"; do
  case "$tmp/" in
    "$input/"*) echo 'TMPDIR must be outside the input trees' >&2; exit 1 ;;
  esac
done
scratch=$(mktemp -d "$tmp/inv43-round-trip.XXXXXXXX")
printf 'RoundTrip output %s\n' "$scratch"
printf 'Pinned Zoltar inputs %s\n' "$pin"
git -C "$repo" archive "$pin" "$parent" | tar -xf - -C "$scratch"
# Use only the committed SolidCore sources and the pinned repository patch.
# Reuse external build artifacts without importing its worktree sources.
export SC="$scratch/solidcore"
git init -q "$SC"
git -C "$sc_source" archive "$sc_pin" | tar -xf - -C "$SC"
git -C "$repo" show "$pin:formal/solidcore/solidcore.patch" | git -C "$SC" apply
ln -s "$sc_build" "$SC/.lake"
printf 'Pinned SolidCore inputs %s plus repository patch\n' "$sc_pin"
export REPO="$repo" TMPDIR="$scratch"
bash "$scratch/$parent/replay.sh"

work=("$scratch"/inv43-replay.*)
cd "${work[0]}"
export LEAN_PATH="$PWD:$SC/.lake/build/lib/lean"
while IFS=$'\t' read -r name _; do
  LEAN_PATH="$LEAN_PATH:$SC/.lake/packages/$name/.lake/build/lib/lean"
done < packages.tsv

cp "$here/RoundTrip.lean" RoundTrip.lean
sha256sum RoundTrip.lean
if ! timeout -k 2s 90s "$lean_bin" -j1 -M 3072 -s 65536 -DmaxHeartbeats=3000000 \
    -DwarningAsError=true -o RoundTrip.olean RoundTrip.lean > RoundTrip.log 2>&1; then
  cat RoundTrip.log >&2
  exit 1
fi
cat RoundTrip.log
printf 'OK Inv43RoundTrip.checkedRoundTrip\n'
