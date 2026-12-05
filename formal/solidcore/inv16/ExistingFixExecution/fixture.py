"""Deploy the constructor assertion fixture with pinned native solc and Anvil."""

import json
from pathlib import Path
import re
import subprocess
from urllib.request import Request, urlopen

FIXTURE = 'ExistingFixFixture.sol'
COORDINATOR = 'contracts/statoblast/SecurityPoolForkCoordinator.sol'


def compile_solidity(solc, sources, settings):
    result = json.loads(subprocess.check_output([solc, '--standard-json'], input=json.dumps({
        'language': 'Solidity',
        'sources': {name: {'content': body} for name, body in sources.items()},
        'settings': settings,
    }), text=True))
    for diagnostic in result.get('errors', []):
        if diagnostic['severity'] == 'error':
            raise SystemExit(diagnostic['formattedMessage'])
    return result['contracts']


def deploy(solc, anvil, sources):
    sources = {**sources, FIXTURE: Path(__file__).with_name(FIXTURE).read_text()}
    contracts = compile_solidity(solc, sources, {
        'viaIR': True,
        'evmVersion': 'osaka',
        'optimizer': {'enabled': True, 'runs': 0},
        'metadata': {'appendCBOR': False, 'bytecodeHash': 'none'},
        'outputSelection': {FIXTURE: {'ExistingFixFixture': ['evm.bytecode.object']}},
    })
    bytecode = contracts[FIXTURE]['ExistingFixFixture']['evm']['bytecode']['object']
    with subprocess.Popen([anvil, '--port', '0', '--hardfork', 'osaka'], stdout=subprocess.PIPE,
                          text=True) as chain:
        try:
            for line in chain.stdout:
                if match := re.search(r'Listening on (127\.0\.0\.1:\d+)', line):
                    break
            else:
                raise SystemExit('Anvil did not start')

            def rpc(method, params):
                body = json.dumps({'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params})
                request = Request(f'http://{match[1]}', body.encode(), {'Content-Type': 'application/json'})
                with urlopen(request, timeout=15) as response:
                    output = json.load(response)
                if 'error' in output:
                    raise SystemExit(f'{method}: {output["error"]}')
                return output['result']

            account = rpc('eth_accounts', [])[0]
            tx = {'from': account, 'data': '0x' + bytecode, 'gas': hex(12_000_000)}
            tx_hash = rpc('eth_sendTransaction', [tx])
            receipt = rpc('eth_getTransactionReceipt', [tx_hash])
            if receipt is None:
                rpc('anvil_mine', ['0x1'])
                receipt = rpc('eth_getTransactionReceipt', [tx_hash])
            if receipt is None or receipt['status'] != '0x1':
                rpc('eth_call', [tx, 'latest'])
                raise SystemExit(f'Deployment fixture reverted: {receipt}')
        finally:
            chain.terminate()
    print('Deployed fixture: Invalid, conflicting raw proposal, prepared reuse, retained sibling', flush=True)
