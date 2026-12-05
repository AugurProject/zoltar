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
    'SharedPoolPriceFeed.sol': '870fbf35ba8644a742e70a51a2a8947c53e0c3257f97c442c11510fe03b1b1dc',
    'SharedPoolReportEscrow.sol': '57d435fa640cef0ce011a52bd796c50c686677dd5578240dd23cac8da5cdbf9e',
    'OraclePriceTypes.sol': '378c11bb635874b4c7128c761818b37336f47afc6e357e9d39947a312c544095',
    'SecurityPool.sol': '62215eb06da7b5b9b78943173d61910540f185a1c773335a86b4e9c1446795bc',
    'SecurityPoolCapitalLedger.sol': '4fe3bf2ccce08870aad6175cc035b0a85dc4389cb49fbed9c108a87bc09c8869',
    'SecurityPoolCapitalLifecycleDelegate.sol': '641935651d95cbaa6359f2b22fac82f05e23379b1b95ee7873b0d2154e585b71',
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
        raise SystemExit('Lean is missing. Pass the Lean 4.28.0 executable with --lean.')
    lean = str(Path(lean).absolute())
    version = subprocess.check_output([lean, '--version'], text=True, cwd=HERE)
    if not version.startswith('Lean (version 4.28.0,'):
        raise SystemExit(f'Expected Lean 4.28.0, got {version.strip()}')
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
