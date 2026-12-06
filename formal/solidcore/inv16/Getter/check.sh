#!/bin/sh
set -eu

package=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
checkout=$(CDPATH= cd -- "$package/../../../.." && pwd)
lean=${LEAN:-lean}
solc=${SOLC:-solc}
: "${INV16_GETTER_IMPORTS:?Set this to the colon-separated checked Lean import directories}"

case "$("$lean" --version)" in
  'Lean (version 4.36.0,'*) ;;
  *) echo 'INV-16 Getter requires Lean 4.36.0' >&2; exit 1 ;;
esac

build=$(mktemp -d "${TMPDIR:-/tmp}/inv16-getter.XXXXXXXX")
trap 'rm -rf -- "$build"' 0
trap 'exit 1' HUP INT TERM
cd "$checkout"
python3 "$package/bind.py" "$solc" "$build/Inv16GetterLayout.lean"

export LEAN_PATH="$build:$INV16_GETTER_IMPORTS"
cd "$build"
"$lean" -o Inv16GetterLayout.olean Inv16GetterLayout.lean
cd "$package"
"$lean" -o "$build/Inv16Getter.olean" Inv16Getter.lean
