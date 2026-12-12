"""Compile the pinned engine/adapter and run their transfer checks on Anvil."""

import json
import re
import subprocess
import sys
from pathlib import Path

from bind_source import compile_sources, load_sources, require, run

HARNESS = 'formal/solidcore/inv19/ProceedsHarness.sol'
ACCOUNT = '0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266'


def bytecode(repo, solc):
    sources = load_sources(repo)
    sources[HARNESS] = (repo / HARNESS).read_text()
    settings = {
        'remappings': ['solidity/contracts/=contracts/'],
        'viaIR': True,
        'evmVersion': 'osaka',
        'optimizer': {'enabled': True, 'runs': 0},
        'metadata': {'appendCBOR': False, 'bytecodeHash': 'none'},
        'outputSelection': {HARNESS: {'ProceedsHarness': ['evm.bytecode.object']}},
    }
    result = compile_sources(solc, sources, settings)
    return '0x' + result['contracts'][HARNESS]['ProceedsHarness']['evm']['bytecode']['object']


def check(anvil, cast, code):
    with subprocess.Popen([anvil, '--port', '0', '--disable-code-size-limit'],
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
                    output = run([cast, 'send', '--json', '--rpc-url', url,
                                  '--unlocked', '--from', ACCOUNT, *args], text=True)
                except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
                    raise SystemExit(f'Cast transaction failed: {label}') from None
                receipt = json.loads(output)
                require(int(receipt['status'], 16) == 1, f'Transaction failed: {label}')
                return receipt

            # name, shortfall, minimum lot, opened, bid lots, eligible,
            # filled lots, fork credit and burn credit
            cases = [
                ('one raw unit', 1, 1, True, 1, True, 1, 1, 0),
                ('one raw unit of surplus', 201, 80, True, 2, True, 2, 201, 1),
                ('partial fill below shortfall', 201, 80, True, 1, True, 1, 101, 0),
                ('opened and empty', 201, 80, True, 0, True, 0, 0, 0),
                ('stale quote cancels', 201, 80, True, 2, False, 0, 0, 0),
                ('unopened', 201, 80, False, 0, False, 0, 0, 0),
            ]
            for name, shortfall, minimum, opened, bid, eligible, fills, fork, burn in cases:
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
    repo, solc, anvil, cast = sys.argv[1:]
    check(anvil, cast, bytecode(Path(repo), solc))
