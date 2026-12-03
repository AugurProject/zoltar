#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
lean=$(realpath "$(command -v "${LEAN:-lean}")")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
bash "$here/../PublicReservations/replay.sh" "$work"
LEAN_PATH="$work" "$lean" -DwarningAsError=true "$here/Prefix.lean" | tee "$work/first-purchase.log"
diff -u "$here/axioms.txt" "$work/first-purchase.log"
