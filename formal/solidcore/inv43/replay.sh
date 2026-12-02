#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO=$(git -C "${REPO:?Set REPO to the Zoltar checkout}" rev-parse --show-toplevel)
SC=$(realpath "${SC:?Set SC to the patched SolidCore dependency checkout}")
SOLC_035=$(realpath "$(command -v "${SOLC_035:-solc-0.8.35}")")
lean_bin=$(realpath -s "$(command -v "${LEAN:-lean}")")
export SC SOLC_035
export LEAN_NUM_THREADS=1
unset LEAN_PATH LEAN_SRC_PATH
ulimit -c 0

scratch_parent=$(realpath "${TMPDIR:-/tmp}")
for input in "$here" "$REPO" "$SC"; do
  case "$scratch_parent/" in
    "$input/"*) echo 'TMPDIR must be outside the input trees' >&2; exit 1 ;;
  esac
done
work=$(mktemp -d "$scratch_parent/inv43-replay.XXXXXXXX")
work=$(realpath "$work")
printf 'Replay output %s\n' "$work"
cd "$work"
mkdir Inv43 generated
cp "$here"/Inv43/*.lean Inv43/
verify_source() {
  local path=$1 pinned=$2 digest=$3
  cp "$REPO/$path" "$pinned"
  printf '%s  %s\n' "$digest" "$pinned" | sha256sum --check
  if ! git -C "$REPO" cat-file blob "HEAD:$path" | cmp -s "$pinned" -; then
    printf 'Checkout HEAD differs from the verified worktree source for %s\n' "$path" >&2
    exit 1
  fi
  printf 'Checkout HEAD and worktree match the replay pin for %s\n' "$path"
}
verify_source solidity/contracts/statoblast/CreationCodeStorage.sol generated/CreationCodeStorage.sol \
  2a1995db9d97e0cc58dbc8dd78e738ff5768845266c0c506f77e89fcdbc64b81
verify_source formal/solidcore/solidcore.patch solidcore.patch \
  f7fd4564e2e8cd97f750bb8619409e327c47f99b48ccefe71b7e04cfe8a23df3
(
  cd "$SC"
  sha256sum --check "$here/solidcore-inputs.sha256"
  find SolidCore -type f -name '*.lean' -print0 |
    LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1
) > solidcore-identity.log
if [[ $(tail -n1 solidcore-identity.log) != "$(cat "$here/solidcore-tree.sha256")" ]]; then
  echo 'Patched SolidCore Lean source tree differs from the replay pin' >&2
  exit 1
fi
git -C "$SC" apply --reverse --check "$work/solidcore.patch"

# Read Lake's pinned package names and revisions without invoking a build.
python3 -I -B - "$SC/lake-manifest.json" > packages.tsv <<'PY'
import json
import sys
from pathlib import Path
for package in json.loads(Path(sys.argv[1]).read_text())['packages']:
    print(package['name'].strip('«»'), package['rev'], sep='\t')
PY
export LEAN_PATH="$work:$SC/.lake/build/lib/lean"
test -f "$SC/.lake/build/lib/lean/SolidCore/Solidity/Checked.olean"
while IFS=$'\t' read -r name revision; do
  package="$SC/.lake/packages/$name"
  if [[ $(git -C "$package" rev-parse HEAD) != "$revision" ]]; then
    printf 'Unexpected revision for %s (expected %s)\n' "$name" "$revision" >&2
    exit 1
  fi
  LEAN_PATH="$LEAN_PATH:$package/.lake/build/lib/lean"
done < packages.tsv

lean_version=$(timeout -k 2s 10s "$lean_bin" --version)
printf '%s\n' "$lean_version"
[[ $lean_version == 'Lean (version 4.28.0,'* ]]
(
  cd generated
  for generator in generate_split.py extract.py generate_store.py; do
    timeout -k 2s 30s python3 -I -B "$here/$generator"
  done
  sha256sum --check "$here/generated.sha256"
  cp GeneratedSplit.lean LoadSource.lean GeneratedStore.lean ../Inv43/
)

for module in GeneratedSplit CopyBoundary AllocationBoundary MemoryBoundary Iteration CopyWhile Prefix WhileFrame PrefixFrame \
    ConstructorEdge CarrierComposition LoadSource LoadProof CreationWorld CreationTrace CarrierInstallation \
    InstalledRead CheckedChunkInput GeneratedStore StoreShape Shape SuffixExecution SuffixTrace StoreLoad HalfBound ChunkABI NamedRuntime NamedDeposit Audit; do
  log="$module.log"
  if ! timeout -k 2s 90s "$lean_bin" -j1 -M 3072 -s 65536 -DmaxHeartbeats=3000000 \
      "-DwarningAsError=true" -o "Inv43/$module.olean" "Inv43/$module.lean" > "$log" 2>&1; then
    cat "$log" >&2
    printf 'Lean failed on Inv43.%s. See %s/%s\n' "$module" "$work" "$log" >&2
    exit 1
  fi
  printf 'OK Inv43.%s\n' "$module"
done
cat Audit.log
