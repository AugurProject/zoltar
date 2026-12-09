"""Compile main's repair auction under the main profile and check its proceeds on Anvil.

Usage: python3 -B test_compiled.py SOLC ANVIL CAST
"""

import json
from pathlib import Path
import re
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from check import REPO, main_compiler_sources, require, run  # noqa: E402

HARNESS = 'formal/solidcore/inv19/Current/ProceedsHarness.sol'
ACCOUNT = '0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266'
# name, shortfall, minimum lot, opened, bid lots, eligible, filled lots, fork credit, burn credit
CASES = [
    ('one raw unit', 1, 1, True, 1, True, 1, 1, 0),
    ('one raw unit of surplus', 201, 80, True, 2, True, 2, 201, 1),
    ('partial fill below shortfall', 201, 80, True, 1, True, 1, 101, 0),
    ('opened and empty', 201, 80, True, 0, True, 0, 0, 0),
    ('stale quote cancels', 201, 80, True, 2, False, 0, 0, 0),
    ('unopened', 201, 80, False, 0, False, 0, 0, 0),
]


def bytecode(solc):
    sources = main_compiler_sources(REPO / 'solidity')
    sources[HARNESS] = (REPO / HARNESS).read_text()
    request = {'language': 'Solidity', 'sources': {k: {'content': v} for k, v in sources.items()}, 'settings': {
        'remappings': ['solidity/contracts/=contracts/'],
        'viaIR': True, 'evmVersion': 'osaka', 'optimizer': {'enabled': True, 'runs': 0},
        'metadata': {'appendCBOR': False, 'bytecodeHash': 'none'},
        'outputSelection': {HARNESS: {'ProceedsHarness': ['evm.bytecode.object']}},
    }}
    output = json.loads(run([solc, '--standard-json'], input=json.dumps(request), text=True))
    errors = [e['formattedMessage'] for e in output.get('errors', []) if e['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    return '0x' + output['contracts'][HARNESS]['ProceedsHarness']['evm']['bytecode']['object']


def check(anvil, cast, code):
    with subprocess.Popen([anvil, '--port', '0', '--disable-code-size-limit', '--hardfork', 'osaka'],
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True) as node:
        try:
            for line in node.stdout:
                match = re.search(r'Listening on (127\.0\.0\.1:\d+)', line)
                if match:
                    break
            else:
                raise SystemExit('Anvil did not start')
            url = 'http://' + match[1]

            def tx(*args):
                label = 'deployment' if args[0] == '--create' else args[0:4]
                try:
                    output = run([cast, 'send', '--json', '--rpc-url', url, '--unlocked', '--from', ACCOUNT, *args], text=True)
                except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
                    raise SystemExit(f'Cast transaction failed: {label}') from None
                receipt = json.loads(output)
                require(int(receipt['status'], 16) == 1, f'Transaction failed: {label}')
                return receipt

            for name, shortfall, minimum, opened, bid, eligible, fills, fork, burn in CASES:
                harness = tx('--create', code)['contractAddress']
                tx('--value', '2000', harness, 'prepare(uint256,uint256,bool,uint256)',
                   str(shortfall), str(minimum), str(opened).lower(), str(bid))
                run([cast, 'rpc', '--rpc-url', url, 'evm_increaseTime', '172800'])
                tx(harness, 'checkClose(bool,uint256,uint256,uint256)',
                   str(eligible).lower(), str(fills), str(fork), str(burn))
                print(f'PASS {name}', flush=True)
        finally:
            node.terminate()


if __name__ == '__main__':
    solc, anvil, cast = sys.argv[1:]
    check(anvil, cast, bytecode(solc))
