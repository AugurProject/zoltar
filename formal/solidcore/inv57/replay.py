"""Check the INV-57 source snapshot and its Lean proof."""

import argparse
import hashlib
from pathlib import Path
import re
import subprocess

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
BASELINE = 'de4776bf5475d37aee5fe609764b6f04eac959f6'
SOURCE_PATHS = {
    'docs/reference/invariants.html',
    'solidity/contracts/ERC20.sol',
    'solidity/contracts/ReputationToken.sol',
    'solidity/contracts/vendor/authorization/AuthorizationSignatures.sol',
    'solidity/contracts/vendor/authorization/ERC20Authorization.sol',
    'solidity/contracts/vendor/authorization/IERC20Authorization.sol',
}
THEOREMS = {
    'consumes_key',
    'preserves_other_key',
    'token_scope',
    'permit_counter_frame',
    'consumed_blocks_any_selector',
    'different_authorizers_independent',
    'both_holders_consume_same_id',
    'permit_preserves_authorizations',
    'permit_deadline',
    'permit_at_deadline',
    'transfer_window',
    'receive_window',
    'transfer_excludes_boundaries',
    'receive_excludes_boundaries',
    'cancellation_ignores_time',
}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default='lean', help='Lean 4.28.0 executable')
    args = parser.parse_args()

    manifest = (HERE / 'sources.sha256').read_text().splitlines()
    paths = [entry.split('  ', 1)[1] for entry in manifest]
    if set(paths) != SOURCE_PATHS or len(paths) != len(SOURCE_PATHS):
        raise SystemExit('Missing, duplicate or unexpected INV-57 source path')
    for entry in manifest:
        expected, relative = entry.split('  ', 1)
        if hashlib.sha256((ROOT / relative).read_bytes()).hexdigest() != expected:
            raise SystemExit(f'Source drift from {BASELINE}: {relative}')
    print(f'INV-57 source and catalogue digests match {BASELINE}', flush=True)

    version = subprocess.check_output([args.lean, '--version'], text=True).strip()
    if not version.startswith('Lean (version 4.28.0,'):
        raise SystemExit(f'Expected Lean 4.28.0. Found {version}')

    proof = subprocess.run(
        [args.lean, '-DwarningAsError=true', str(HERE / 'Inv57.lean')],
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )
    print(proof.stdout, end='')
    proof.check_returncode()

    reports = re.findall(
        r"^'Inv57\.(\w+)' (?:does not depend on any axioms|depends on axioms: \[(.*?)\])$",
        proof.stdout,
        re.MULTILINE,
    )
    if {name for name, _ in reports} != THEOREMS or len(reports) != len(THEOREMS):
        raise SystemExit('Missing or unexpected INV-57 theorem reports')
    for name, axioms in reports:
        if axioms and set(axioms.split(', ')) - {'propext', 'Quot.sound'}:
            raise SystemExit(f'Unexpected axioms in {name}: {axioms}')


if __name__ == '__main__':
    main()
