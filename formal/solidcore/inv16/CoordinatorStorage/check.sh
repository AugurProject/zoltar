#!/bin/sh
set -eu

package=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
checkout=$(CDPATH= cd -- "$package/../../../.." && pwd)
lean=${LEAN:-lean}
solc=${SOLC:-solc}
: "${INV16_READBACK_IMPORTS:?Set this to the colon-separated checked Lean import directories}"

case "$("$lean" --version)" in
  'Lean (version 4.36.0,'*) ;;
  *) echo 'INV-16 CoordinatorStorage requires Lean 4.36.0' >&2; exit 1 ;;
esac

build=$(mktemp -d "${TMPDIR:-/tmp}/inv16-coordinator-storage.XXXXXXXX")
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

export PYTHONDONTWRITEBYTECODE=1
python3 "$package/../Getter/bind.py" "$solc" "$build/Inv16GetterLayout.lean"
python3 "$package/bind_current.py" "$solc" "$profile" "$build"

proof="$package/Inv16CoordinatorStorage.lean"
if rg -n '\b(sorry|admit|axiom|unsafe|native_decide)\b' "$proof"; then
  exit 1
fi

export LEAN_PATH="$build:$INV16_READBACK_IMPORTS"
"$lean" --root="$build" -o "$build/Inv16CoordinatorStorageLayout.olean" "$build/Inv16CoordinatorStorageLayout.lean"
"$lean" --root="$build" -o "$build/Inv16GetterLayout.olean" "$build/Inv16GetterLayout.lean"
"$lean" --root="$package/../Getter" -o "$build/Inv16Getter.olean" "$package/../Getter/Inv16Getter.lean"
"$lean" --root="$package/../Readback" -o "$build/Inv16Readback.olean" "$package/../Readback/Inv16Readback.lean"
"$lean" --root="$package" -o "$build/Inv16CoordinatorStorage.olean" "$proof" > "$build/proofs.log" || {
  cat "$build/proofs.log"
  exit 1
}
cat "$build/proofs.log"
if rg -n 'sorryAx' "$build/proofs.log"; then
  exit 1
fi
