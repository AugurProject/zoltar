"""Check the exact Solidity inputs for the INV-25 source projection."""

from hashlib import sha256
from pathlib import Path

BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
SOURCES = {
    'Constants.sol':
        '2167c7510ccc9e93fdb6ea6b6fa89007c41a438db00274d99dcb9b37b2d68786',
    'statoblast/EscalationGame.sol':
        '5e9d22af9044d287b257c588ddc95235feb8099f760f6e9a4d2f26f3768671c5',
    'statoblast/EscalationGameCalculations.sol':
        '65b130e9ba7ee92b398159b4b2b4744151cae4ac89e69e3561a61961b7f49d2e',
    'statoblast/EscalationGameCarry.sol':
        '754af952ffa1565a8a32a757a278d654f6fc801911efdb2ba068ab29eddaa1b4',
    'statoblast/EscalationGameDepositDelegate.sol':
        '2623044e906ed858bef2f6eb75e5ab63d8a58d3615c875f405a1dc4b1a9aa2cd',
    'statoblast/EscalationGameMath.sol':
        'a666d75b75a9709385801884817119fdfe8e478cd9d3588d8ea43f30b00a780f',
    'statoblast/EscalationGameRepCustody.sol':
        '55e5c196d2c625e7352e3f5f7416df41c93fe9d8b444eb1dcce35595b5db8b30',
    'statoblast/EscalationGameSettlement.sol':
        '926e7f3c70926c4d424f730db189f835283bd18c8e266e0fae0035a0f82b9108',
    'statoblast/EscalationGameState.sol':
        '21c5bcf9cf3a33a45ab2df03da232e974001389804e6d7d609f3da3c48796c41',
    'statoblast/EscalationGameStorage.sol':
        '7638d456d045d39d96d2dd207650b17b627fa6746aaeda9753f25f891caee646',
    'statoblast/EscalationGameTypes.sol':
        '14164f0a25beb6cd94e021335d29fbc6017a1c4c1bbbd84a1d50b7a41d682e69',
    'statoblast/QuestionLedger.sol':
        '2d0e063ed5ffbaff4231aa0883c61f325e4fb20816cf54b5073226e2375e8f10',
    'statoblast/factories/EscalationGameFactory.sol':
        'd28f24f582b759f51bfc336c7cb1062b431b91e3cae7cc5f055cf7e09062a0ca',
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
