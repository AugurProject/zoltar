#!/bin/sh
set -eu

package=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
checkout=$(CDPATH= cd -- "$package/../../../.." && pwd)
lean=${LEAN:-lean}
solc=${SOLC:-solc}
: "${INV16_READBACK_IMPORTS:?Set this to the colon-separated checked Lean import directories}"
: "${INV16_CACHED_EDGES_SOURCE:?Set this to the edge definitions used by the cached Composition build}"

case "$("$lean" --version)" in
  'Lean (version 4.36.0,'*) ;;
  *) echo 'INV-16 Readback requires Lean 4.36.0' >&2; exit 1 ;;
esac

build=$(mktemp -d "${TMPDIR:-/tmp}/inv16-readback.XXXXXXXX")
trap 'rm -rf -- "$build"' 0
trap 'exit 1' HUP INT TERM
cd "$checkout"
profile=${INV16_COMPILER_PROFILE:-}
if [ -z "$profile" ]; then
  test -d node_modules
  profile="$build/profile.json"
  bun -e '
    import { loadContractSources, createMainCompilerSources } from "./solidity/ts/compile.ts"
    console.log(JSON.stringify(Object.fromEntries(createMainCompilerSources(await loadContractSources()))))
  ' > "$profile"
fi

# Recheck the slice at the readback baseline while retaining the selector's
# exact Git blob and compiler-input checks.
PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$package/../Coordinator${PYTHONPATH:+:$PYTHONPATH}"   python3 -c '
import select_edges
select_edges.BASELINE = "4e35331bcc"
select_edges.main()
' "$solc" "$profile" "$build"
cmp "$build/Inv16CoordinatorEdges.lean" "$INV16_CACHED_EDGES_SOURCE"
python3 "$package/../Getter/bind.py" "$solc" "$build/Inv16GetterLayout.lean"

if rg -n '\b(sorry|admit|axiom|unsafe|native_decide)\b' "$package/Inv16Readback.lean"; then
  exit 1
fi

export LEAN_PATH="$build:$INV16_READBACK_IMPORTS"
"$lean" --root="$build" -o "$build/Inv16GetterLayout.olean" "$build/Inv16GetterLayout.lean"
"$lean" --root="$package/../Getter" -o "$build/Inv16Getter.olean" "$package/../Getter/Inv16Getter.lean"
"$lean" --root="$package" -o "$build/Inv16Readback.olean" "$package/Inv16Readback.lean" > "$build/proofs.log" || {
  cat "$build/proofs.log"
  exit 1
}
cat "$build/proofs.log"
if rg -n 'sorryAx' "$build/proofs.log"; then
  exit 1
fi
