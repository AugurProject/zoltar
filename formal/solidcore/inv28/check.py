"""Replay the canonical observation proof using only Python and Lean."""
import argparse
from hashlib import sha256
from pathlib import Path
import re
import subprocess

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
FEED = REPO / 'solidity/contracts/statoblast/SharedPoolPriceFeed.sol'
FEED_SHA256 = '781a237ffa6cb06a7f946c5f729b3c6e0c6210c17f9e4c9ecd79618cedfeb668'
CLAIM = (
    'Canonical price, accepted epoch, observation timestamp and both funded exposure limits '
    'update together on a strictly newer accepted observation. An equal-time accepted report '
    'may authorize its sponsor’s operations but cannot overwrite that tuple or extend expiry. '
    'With different prices at the same timestamp, the first accepted observation matters.'
)
THEOREMS = {'newer_report', 'equal_report', 'rejected_report', 'first_accepted'}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    if sha256(FEED.read_bytes()).hexdigest() != FEED_SHA256:
        raise SystemExit('SharedPoolPriceFeed changed. Review the source correspondence.')
    catalog = (REPO / 'docs/reference/invariants.html').read_text()
    entries = re.findall(r'<details\b[^>]*\bid="inv-28"[^>]*>(.*?)</details>', catalog, re.S)
    claims = [claim for entry in entries for claim in
              re.findall(r'<div class="invariant-property">(.*?)</div>', entry, re.S)]
    if [' '.join(claim.split()) for claim in claims] != [CLAIM]:
        raise SystemExit('Expected the audited INV-28 property.')
    version = subprocess.check_output([args.lean, '--version'], text=True)
    if not version.startswith('Lean (version 4.36.0,'):
        raise SystemExit('Expected Lean 4.36.0')
    log = subprocess.check_output([args.lean, '-DwarningAsError=true', 'Inv28.lean'], cwd=HERE, text=True)
    audited = re.findall(r"^'Inv28\.(\w+)' depends on axioms: \[propext\]$", log, re.M)
    if sorted(audited) != sorted(THEOREMS):
        raise SystemExit(f'Unexpected theorem audit:\n{log}')
    print(f'Passed source checks and all {len(audited)} INV-28 theorem audits.')


if __name__ == '__main__':
    main()
