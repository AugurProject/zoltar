"""Pin INV-67 replay inputs on main.

`solidity/contracts` must equal main 4e35331bcc except the branch's one test-only file, the
INV-35 harness wrapper from f8787e6eb6, which is pinned by its blob. Formal inputs given on the
command line must match the reviewed digests in dependencies.sha256, because main has no formal
tree to compare against.

Usage: python3 -IB formal/solidcore/inv67/pins.py FORMAL_PATH...   (run from the repository root)
"""
import hashlib
from pathlib import Path
import subprocess
import sys

BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
BRANCH_ONLY = {
    'solidity/contracts/trading/test/TwoWayConstantProductMathHarness.sol':
        'ee717e0a1b4214a388f67fba13c3786b45e7213f',
}
HERE = Path(__file__).resolve().parent


def main(paths):
    drift = subprocess.check_output(['git', 'diff', '--name-only', BASELINE, '--', 'solidity/contracts'],
                                    text=True).split()
    for path in drift:
        blob = subprocess.check_output(['git', 'hash-object', path], text=True).strip()
        if BRANCH_ONLY.get(path) != blob:
            raise SystemExit(f'Source differs from {BASELINE}: {path}')
    pins = dict(reversed(line.split('  ', 1)) for line in (HERE / 'dependencies.sha256').read_text().splitlines())
    for path in paths:
        if pins.get(path) != hashlib.sha256(Path(path).read_bytes()).hexdigest():
            raise SystemExit(f'Proof input drift: {path}')


if __name__ == '__main__':
    main(sys.argv[1:])
