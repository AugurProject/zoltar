"""Check the exact Solidity inputs for the INV-25 source projection."""

from hashlib import sha256
from pathlib import Path

BASELINE = 'dfde6bb0652cf8c92ea8341fc20ead5fd32b296b'
SOURCES = {
    'Constants.sol':
        '206a2cc4aa73cf1ed0c2d5c310eab5f49533c1eee87d4adfa6c352742bca4c01',
    'statoblast/EscalationGame.sol':
        '13a69ae0b14f3a3c5bbff2c36614561f487c17bd0ab859594d76ec9debd72399',
    'statoblast/EscalationGameCalculations.sol':
        '290b776108ced833ae6e472b7c4ea6c6fb07fdb37f6b558e969ccc519ac7b0c4',
    'statoblast/EscalationGameCarry.sol':
        'd8d8d1b203dc15750776046dfb8bd7224fec4b6e9e5ae5ba95a34e42e26f0ab8',
    'statoblast/EscalationGameDepositDelegate.sol':
        '5f6866b2fb957e15e0dcf3fd48f74c1a4a830ebe0c5bde51ec59ac89cfa8db66',
    'statoblast/EscalationGameProofVerifier.sol':
        '7477b026a1c57a0be72f3f5a5d3d5991fb6a4c796a4124a1d9ee06bd4fc3f42e',
    'statoblast/EscalationGameRepCustody.sol':
        '6fd3500c4803b40d640fa0f8d976d2f2154e1718b0c2dfabb5c19d6d3d5021a3',
    'statoblast/EscalationGameSettlement.sol':
        '0a161055191033b833e2a693767e110d553758541258900e7b8e87bdd8015a24',
    'statoblast/EscalationGameState.sol':
        '5321668ecca5e8efe19e79f13dff84f8f4838bffd4a3666e6f656453ecd60c3c',
    'statoblast/EscalationGameStorage.sol':
        '617b7028fec26a9f01bed19d6b1223080dcf76f7a267cc6c506190ff3d5e108e',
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
