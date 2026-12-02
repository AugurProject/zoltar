"""Check the exact Solidity inputs for the INV-25 source projection."""

from hashlib import sha256
from pathlib import Path

BASELINE = 'da63b76ac74ccd4c8074e9377f87955baeadc20a'
SOURCES = {
    'Constants.sol':
        '206a2cc4aa73cf1ed0c2d5c310eab5f49533c1eee87d4adfa6c352742bca4c01',
    'statoblast/EscalationGame.sol':
        '616fc9e7e5f50f565673d175e66af4bcc22cdc0a9bda38590adf4417d00db0ac',
    'statoblast/EscalationGameCalculations.sol':
        '07203d1939d5181e70cec5741dfc8484c17ec2c970a8f33bbbdab84ff68fe36f',
    'statoblast/EscalationGameCarry.sol':
        'd8d8d1b203dc15750776046dfb8bd7224fec4b6e9e5ae5ba95a34e42e26f0ab8',
    'statoblast/EscalationGameDepositDelegate.sol':
        '22123763e97dccf229b6e509c3ec286675b07aa97b6cee01a76b2bc6cd146367',
    'statoblast/EscalationGameProofVerifier.sol':
        'c631c325eb9d83c9bb506645e8af6b0083063d5ea30b4e2103d6e81559987681',
    'statoblast/EscalationGameRepCustody.sol':
        '6fd3500c4803b40d640fa0f8d976d2f2154e1718b0c2dfabb5c19d6d3d5021a3',
    'statoblast/EscalationGameSettlement.sol':
        'b8342f92c0fc8df85d1b751a8a3eeb8940eb9bb30e9512a58f6f3dcd1bbcce23',
    'statoblast/EscalationGameState.sol':
        'faaeb3180a3fb6b41ffb8a4a7b65c54784dd0b10b55ecc550ebfb5ba73b767e7',
    'statoblast/EscalationGameStorage.sol':
        '0c208487d8b84dfb741644d8b03c35bae113319dcb51c79bed76f09ab5c77bd8',
    'statoblast/EscalationGameTypes.sol':
        '5cd972d3a943567f75d9f1e5fd8ad91609c9f5672e5f04686fa13fd9f2b2f6a3',
    'statoblast/QuestionLedger.sol':
        '5dd8bd4af355ee78d085431ad4ab71a7487a6b6a8e0ddd48c91d5a2f1bb6c65b',
    'statoblast/QuestionLedgerDelegate.sol':
        'bab9a8b401b37760cbf3eb3b3cc826f4a46ecb7fd6c107f47d8f93acf5ca3018',
    'statoblast/factories/EscalationGameFactory.sol':
        '54ebc6b15699df48c5a6fc701c5c6129f18e0e84ea617ae24597c6627569c2b4',
}


def main():
    contracts = Path(__file__).resolve().parents[3] / 'solidity/contracts'
    mismatches = []
    for path, digest in SOURCES.items():
        source = contracts / path
        if not source.is_file() or sha256(source.read_bytes()).hexdigest() != digest:
            mismatches.append(path)
    if mismatches:
        raise SystemExit('INV-25 source mismatch: ' + ', '.join(mismatches))
    print(f'INV-25: {len(SOURCES)} Solidity source files match {BASELINE}')


if __name__ == '__main__':
    main()
