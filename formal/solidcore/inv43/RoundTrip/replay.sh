#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
pin=521ff4b25d7ba119e2ae18e10ac50df3a1358db7
parent=formal/solidcore/inv43
lean_bin=$(realpath -s "$(command -v "${LEAN:-lean}")")
sc_source=$(realpath "${SC:?Set SC to the SolidCore Git checkout}")
sc_build=$(realpath "${SC_BUILD:-$sc_source/.lake}")
sc_pin=e35dfa436c3855f16a9ed15d251ec5c640dd4399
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
(cd "$repo" && python3 -IB formal/solidcore/inv-pr3/pr3_reviewed.py overlay "$scratch")
# Run the current compiler verification against the archived proof and generators.
cp "$here/../replay.sh" "$scratch/$parent/replay.sh"
export SC="$scratch/solidcore"
git clone --quiet --local --no-checkout "$sc_source" "$SC"
git -C "$SC" checkout --quiet --detach "$sc_pin"
ln -s "$sc_build" "$SC/.lake"
printf 'Pinned SolidCore inputs %s\n' "$sc_pin"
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
