#!/bin/sh
set -eu

package=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$package/../../../.."

solc=${SOLC:-solc}
lean=${LEAN:-lean}
decode=${INV16_DECODE_CACHE:-/tmp/fixed-invalid-decode.dglDp74L}
write=${INV16_WRITE_CACHE:-/tmp/zoltar-no-set.vcOmT9YX}
case "$("$lean" --version)" in
  'Lean (version 4.36.0,'*) ;;
  *) echo 'INV-16 Coordinator requires Lean 4.36.0' >&2; exit 1 ;;
esac
test -r "$decode/FixedInvalid.olean"
test -r "$decode/SourceSlice.olean"
test -r "$write/AlreadyFixed.olean"
test -r "$write/FirstWrite.olean"

build=$(mktemp -d "${TMPDIR:-/tmp}/inv16-coordinator.XXXXXXXX")
trap 'rm -rf -- "$build"' 0
trap 'exit 1' HUP INT TERM
profile=${INV16_COMPILER_PROFILE:-}
if [ -z "$profile" ]; then
  test -d node_modules
  profile="$build/profile.json"
  bun -e '
    import { loadContractSources, createMainCompilerSources } from "./solidity/ts/compile.ts"
    console.log(JSON.stringify(Object.fromEntries(createMainCompilerSources(await loadContractSources()))))
  ' > "$profile"
fi
python3 "$package/select_edges.py" "$solc" "$profile" "$build"

if rg -n '\b(sorry|admit|axiom|unsafe|native_decide)\b' \
    "$build/Inv16CoordinatorEdges.lean" "$package/Inv16Coordinator.lean"; then
  exit 1
fi
export LEAN_PATH="$build:$decode:$write"
"$lean" --root="$build" -o "$build/Inv16CoordinatorEdges.olean" "$build/Inv16CoordinatorEdges.lean"
"$lean" --root="$package" -o "$build/Inv16Coordinator.olean" "$package/Inv16Coordinator.lean" > "$build/proofs.log"
cat "$build/proofs.log"
if rg -n 'sorryAx' "$build/proofs.log"; then
  exit 1
fi
