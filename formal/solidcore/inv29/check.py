"""Check the current source binding and kernel audit for INV-29."""
import argparse
from hashlib import sha256
from pathlib import Path
import re
import shutil
import subprocess

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
CONTRACTS = REPO / 'solidity/contracts/statoblast'
SOURCES = {
    'SharedPoolPriceFeed.sol': '781a237ffa6cb06a7f946c5f729b3c6e0c6210c17f9e4c9ecd79618cedfeb668',
    'SharedPoolReportEscrow.sol': '7c22ebafe00e2031038e13215ad486e7b5045aa4ee85201443609c3dcaa609ab',
    'OraclePriceTypes.sol': '5d3a3ecb5de5a3a46d5e74640d34474de2c0e98de90369d8634b20a92fe840f6',
    'SecurityPool.sol': '866c46883d39d9a53ba51cee8b8e539333bb1d1d420e0dab1d0b19df89ed5184',
    'SecurityPoolCapitalLedger.sol': '34853c32c53ec35e54b2bf350d333621769c78812e7535744a5dcc3f0b55cbe5',
    'SecurityPoolCapitalLifecycleDelegate.sol': '24f37e3e5c81080b944a04e97d301619642f18153ad3bc20e3b5ef34a03d09a9',
    'openOracle/OpenOracle.sol': '7afa3edc2c0fb21ea560e67ad5220e461e9b5d3ef9dd68d18081ffef2d157728',
}
CLAIM = (
    'Recovery of a deferred report uses its original settlement time. Running recovery later '
    'cannot buy another validity window. An upstream settlement and a terminal local result '
    'are distinct states. Once terminal, the report cannot run the local batch a second time.'
)
THEOREMS = {
    'recovery_clock',
    'recovery_at_or_after_expiry',
    'delay_cannot_restore_freshness',
    'settled_clock_frozen',
    'expired_after_settlement_cannot_be_accepted',
    'active_processing_blocks_completion',
    'settled_pending',
    'deferred_callback',
    'unsettled_recovery',
    'stale_recovery_retires',
    'terminal_is_absorbing',
    'single_local_batch',
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    for path, digest in SOURCES.items():
        if sha256((CONTRACTS / path).read_bytes()).hexdigest() != digest:
            raise SystemExit(f'{path} changed. Review the source correspondence.')

    catalogue = (REPO / 'docs/reference/invariants.html').read_text(encoding='utf-8')
    entries = re.findall(r'<details\b[^>]*\bid="inv-29"[^>]*>(.*?)</details>', catalogue, re.S)
    claims = [claim for entry in entries for claim in
              re.findall(r'<div class="invariant-property">(.*?)</div>', entry, re.S)]
    if [' '.join(claim.split()) for claim in claims] != [CLAIM]:
        raise SystemExit('Expected the audited INV-29 property.')

    lean = shutil.which(args.lean)
    if lean is None:
        raise SystemExit('Lean is missing. Pass the Lean 4.36.0 executable with --lean.')
    lean = str(Path(lean).absolute())
    version = subprocess.check_output([lean, '--version'], text=True, cwd=HERE)
    if not version.startswith('Lean (version 4.36.0,'):
        raise SystemExit(f'Expected Lean 4.36.0, got {version.strip()}')
    proof = subprocess.run(
        [lean, '-DwarningAsError=true', 'Inv29.lean'],
        cwd=HERE, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    audited = re.findall(r"^'Inv29\.(\w+)' depends on axioms: \[propext\]$", proof.stdout, re.M)
    if proof.returncode or sorted(audited) != sorted(THEOREMS):
        raise SystemExit(f'Unexpected theorem audit:\n{proof.stdout}')
    print(f'Passed source checks and all {len(audited)} INV-29 theorem audits.')


if __name__ == '__main__':
    main()
