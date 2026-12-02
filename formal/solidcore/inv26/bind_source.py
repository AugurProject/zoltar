"""Check the catalogue entry and Solidity inputs used by the INV-26 projection."""

from hashlib import sha256
from pathlib import Path

BASELINE = 'da63b76ac74ccd4c8074e9377f87955baeadc20a'
CATALOGUE = 'docs/reference/invariants.html'
ENTRY = '7e0fc1ef2e72d90ed62a529f2e6ef52601156793f208ec1ea667a5c35a9eb8b1'
SOURCES = {
    'solidity/contracts/statoblast/EscalationGameCarry.sol':
        'd8d8d1b203dc15750776046dfb8bd7224fec4b6e9e5ae5ba95a34e42e26f0ab8',
    'solidity/contracts/statoblast/EscalationGameDepositDelegate.sol':
        '22123763e97dccf229b6e509c3ec286675b07aa97b6cee01a76b2bc6cd146367',
    'solidity/contracts/statoblast/EscalationGameProofVerifier.sol':
        'c631c325eb9d83c9bb506645e8af6b0083063d5ea30b4e2103d6e81559987681',
    'solidity/contracts/statoblast/EscalationGameTypes.sol':
        '5cd972d3a943567f75d9f1e5fd8ad91609c9f5672e5f04686fa13fd9f2b2f6a3',
    'solidity/contracts/statoblast/MerkleMountainRange.sol':
        '8bb615da83ec3cab65f0583212769b964e0fc2b5e7cc9ece722283edd5f2a804',
}


def main():
    root = Path(__file__).resolve().parents[3]
    marker = b'id="inv-26">'
    catalogue = (root / CATALOGUE).read_bytes()
    if catalogue.count(marker) != 1:
        raise SystemExit('Expected exactly one INV-26 catalogue entry')
    entry, end, _ = catalogue.split(marker, 1)[1].partition(b'</details>')
    if not end or sha256(entry).hexdigest() != ENTRY:
        raise SystemExit('INV-26 catalogue entry differs from the proof baseline')

    for path, digest in SOURCES.items():
        if sha256((root / path).read_bytes()).hexdigest() != digest:
            raise SystemExit(f'INV-26 source mismatch: {path}')
    print(f'INV-26 catalogue and {len(SOURCES)} Solidity inputs match {BASELINE}')


if __name__ == '__main__':
    main()
