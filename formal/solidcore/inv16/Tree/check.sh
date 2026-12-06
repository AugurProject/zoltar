#!/bin/sh
set -eu

package=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
source_root=${INV16_SOURCE_ROOT:-"$package/../../../.."}
(
  cd "$source_root"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum -c "$package/sources.sha256"
  else
    shasum -a 256 -c "$package/sources.sha256"
  fi
)

lean=${LEAN:-lean}
case "$("$lean" --version)" in
  'Lean (version 4.36.0,'*) ;;
  *) echo 'INV-16 Tree requires Lean 4.36.0' >&2; exit 1 ;;
esac

build=$(mktemp -d "${TMPDIR:-/tmp}/inv16-tree.XXXXXXXX")
trap 'rm -rf -- "$build"' 0
trap 'exit 1' HUP INT TERM
checked=${INV16_CHECKED_DEPENDENCIES:-}
export LEAN_PATH="$build${checked:+:$checked}"
cd "$package"

if [ -z "$checked" ]; then
  for module in Inv16AncestorModel Inv16Ancestor Inv16AncestorSplit Inv16PathComposition Inv16ValidPops; do
    "$lean" -o "$build/$module.olean" "$module.lean"
  done
fi
for module in Inv16PathBound Inv16Preservation Inv16Tree; do
  "$lean" -o "$build/$module.olean" "$module.lean"
done
