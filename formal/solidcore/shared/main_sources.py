"""Main compiler profile sources, built as solidity/ts/compile.ts builds them.

`createMainCompilerSources` compiles every contract with the main 0.8.39 pragma: the
imported WETH9 and Multicall3 sources and the OpenOracle sources carrying their exact
pragma are rewritten, and the OpenOracle vendor files are also visible under their
`@openzeppelin/contracts/` import prefix. Keys are relative to `solidity/`.
"""

from pathlib import Path

MAIN_PRAGMA = 'pragma solidity 0.8.39;'
OPEN_ORACLE = 'contracts/statoblast/openOracle/OpenOracle.sol'
OPEN_ORACLE_PREFIX = 'contracts/statoblast/openOracle/'
OPEN_ORACLE_VENDOR_PREFIX = 'contracts/statoblast/openOracle/openzeppelin/contracts/'
OPEN_ORACLE_PRAGMA = 'pragma solidity 0.8.28;'
IMPORT_PREFIX = '@openzeppelin/contracts/'


def main_compiler_sources(solidity: Path) -> dict[str, str]:
    files = {path.relative_to(solidity).as_posix(): path.read_text(encoding='utf-8').replace('\r\n', '\n')
             for path in sorted((solidity / 'contracts').rglob('*.sol'))}
    sources = dict(files)
    for name in ('contracts/statoblast/WETH9.sol', 'contracts/statoblast/Multicall3.sol'):
        if name in files:
            sources[name] = files[name].replace('pragma solidity 0.8.35;', MAIN_PRAGMA, 1)
    if OPEN_ORACLE not in files:
        return sources
    if OPEN_ORACLE_PRAGMA not in files[OPEN_ORACLE]:
        raise ValueError(f'Expected {OPEN_ORACLE} to include {OPEN_ORACLE_PRAGMA}')
    for name, text in files.items():
        if name.startswith(OPEN_ORACLE_PREFIX) and OPEN_ORACLE_PRAGMA in text:
            sources[name] = text.replace(OPEN_ORACLE_PRAGMA, MAIN_PRAGMA, 1)
    for name, text in files.items():
        if name.startswith(OPEN_ORACLE_VENDOR_PREFIX):
            sources[IMPORT_PREFIX + name[len(OPEN_ORACLE_VENDOR_PREFIX):]] = text
    return sources
