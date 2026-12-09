"""Supply the current INV-16 compiler input from its pinned import closure."""

import json
from pathlib import Path
import subprocess
import sys

BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
ORACLE = 'contracts/statoblast/openOracle/'
VENDOR = ORACLE + 'openzeppelin/contracts/'
ALIAS = '@openzeppelin/contracts/'


def compiler_sources():
    units = Path(__file__).with_name('current-source-units.txt')
    sources = {}
    for unit in units.read_text().splitlines():
        is_alias = unit.startswith(ALIAS)
        local = VENDOR + unit.removeprefix(ALIAS) if is_alias else unit
        path = Path('solidity', local)
        current = path.read_bytes()
        pinned = subprocess.check_output(['git', 'show', f'{BASELINE}:{path.as_posix()}'])
        if current != pinned:
            raise ValueError(f'{path} differs from {BASELINE}')
        source = current.decode().replace('\r\n', '\n')
        # The main compiler profile (solidity/ts/compile.ts) compiles OpenOracle's exact 0.8.28
        # pragma and the imported WETH9/Multicall3 0.8.35 pragma as the main 0.8.39 pragma.
        if not is_alias and local.startswith(ORACLE):
            source = source.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.39;', 1)
        if local in ('contracts/statoblast/WETH9.sol', 'contracts/statoblast/Multicall3.sol'):
            source = source.replace('pragma solidity 0.8.35;', 'pragma solidity 0.8.39;', 1)
        sources[unit] = source
    return sources


if __name__ == '__main__':
    Path(sys.argv[1]).write_text(json.dumps(compiler_sources()))
