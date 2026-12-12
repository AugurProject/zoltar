"""Check INV-06 source correspondence and run direct current conversion fixtures."""

import argparse
import json
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryFile
import time
from urllib.request import Request, urlopen

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
PUBLISHED = 'df8c953f8482dd5759b9e74a014391c3b295c633'


def git(*args):
    return subprocess.check_output(['git', *args], cwd=REPO)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


HARNESS = 'contracts/test/statoblast/InvariantMathHarness.sol'
MATH = 'contracts/statoblast/SecurityPoolSettlementMath.sol'
OZ = 'contracts/statoblast/openOracle/openzeppelin/contracts/utils/'
OZ_INPUTS = tuple(OZ + name for name in ('Panic.sol', 'math/Math.sol', 'math/SafeCast.sol'))
INPUTS = (HARNESS, MATH, *OZ_INPUTS,
          'contracts/statoblast/OraclePriceMath.sol',
          'contracts/statoblast/OraclePriceTypes.sol',
          'contracts/statoblast/SecurityPoolUtils.sol',
          'contracts/trading/TwoWayConstantProductMath.sol')
SCALE = 10**9
CLAUSE = ('Immediately redeeming exactly the new units from a successful funded-book mint returns either '
          '<code>C</code> or <code>C−1</code> raw units, holding fee remainder and book composition otherwise fixed. '
          'This bound applies to the two unit-conversion functions. A full user transaction can also pay fees or '
          'acquire other rights.')


def compile_sources(solc, sources, bytecode=False):
    selection = {'*': {'': ['ast']}}
    if bytecode:
        selection[HARNESS] = {'': ['ast'], 'InvariantMathHarness': [
            'evm.bytecode.object', 'evm.methodIdentifiers',
        ]}
    request = {
        'language': 'Solidity',
        'sources': {name: {'content': data.decode()} for name, data in sources.items()},
        'settings': {
            'viaIR': True,
            'evmVersion': 'osaka',
            'optimizer': {'enabled': True, 'runs': 0},
            'outputSelection': selection,
        },
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json'], input=json.dumps(request), text=True, timeout=120))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    return output


def declarations(output, sources, path):
    top = output['sources'][path]['ast']['nodes']
    contract, = (node for node in top if node['nodeType'] == 'ContractDefinition')
    require(contract['contractKind'] == 'library' and not contract['baseContracts'],
            f'Expected a standalone library at {path}')

    def source(node):
        start, length, _ = map(int, node['src'].split(':'))
        return sources[path][start:start + length]

    imports = [source(node) for node in top if node['nodeType'] == 'ImportDirective']
    names = ('SCALE', 'LIMIT', 'mintUnits', 'cashForUnits', 'netCash', 'rawValue')
    members = {}
    for name in names:
        matching = [node for node in contract['nodes'] if node.get('name') == name]
        require(len(matching) == 1, f'Expected exactly one {name} in {path}')
        members[name] = source(matching[0])
    return imports, members


def bind_sources(solc):
    version = subprocess.check_output([solc, '--version'], text=True)
    require('Version: 0.8.35+commit.47b9dedd.' in version, 'Expected native solc 0.8.35')
    # The replay proves only the clause recorded in the catalogue at the published
    # baseline. The newer current-catalogue clause is not claimed here.
    catalogue = git('show', f'{PUBLISHED}:docs/reference/invariants.html').decode()
    entry = re.search(r'<details\b[^>]*\bid="inv-06"[^>]*>(.*?)</details>', catalogue, re.S)
    clause = re.search(r'<div class="invariant-property">(.*?)</div>', entry[1], re.S) if entry else None
    require(clause and ' '.join(clause[1].split()) == CLAUSE, 'INV-06 required property changed')

    historical = {path: git('show', f'{PUBLISHED}:solidity/{path}') for path in INPUTS}
    current = {path: (REPO / 'solidity' / path).read_bytes() for path in INPUTS}
    for path in (HARNESS, *OZ_INPUTS):
        require(current[path] == historical[path], f'Published source differs: {path}')
    compiled = compile_sources(solc, current, bytecode=True)
    baseline = compile_sources(solc, historical)
    old_imports, old_members = declarations(baseline, historical, MATH)
    imports, members = declarations(compiled, current, MATH)
    require(imports == old_imports, 'Settlement math imports differ')
    for name, declaration in members.items():
        require(declaration == old_members[name], f'Settlement declaration differs: {name}')
    print(f'INV-06 baseline catalogue clause at {PUBLISHED[:10]}, harness, conversion declarations and '
          'OpenZeppelin sources verified')
    return compiled['contracts'][HARNESS]['InvariantMathHarness']['evm']


def execute(anvil, evm):
    with TemporaryFile() as logs, subprocess.Popen(
        [anvil, '--host', '127.0.0.1', '--port', '0', '--hardfork', 'osaka', '--color', 'never'],
        stdout=logs, stderr=logs,
    ) as process:
        try:
            address = None
            for _ in range(100):
                logs.seek(0)
                address = next((line.split()[-1].decode() for line in logs
                                if line.startswith(b'Listening on 127.0.0.1:')), None)
                if address or process.poll() is not None:
                    break
                time.sleep(0.1)
            require(address, 'Anvil did not start')

            def rpc(method, *params):
                body = json.dumps({'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params})
                request = Request(f'http://{address}', body.encode(), {'Content-Type': 'application/json'})
                with urlopen(request, timeout=20) as response:
                    output = json.load(response)
                require('result' in output, f'{method}: {output.get("error")}')
                return output['result']

            sender = rpc('eth_accounts')[0]
            transaction = rpc('eth_sendTransaction', {
                'from': sender, 'data': '0x' + evm['bytecode']['object'], 'gas': hex(15_000_000),
            })
            for _ in range(100):
                receipt = rpc('eth_getTransactionReceipt', transaction)
                if receipt:
                    break
                time.sleep(0.1)
            require(receipt and receipt['status'] == '0x1', f'Harness deployment failed: {receipt}')

            def call(name, *args):
                signature = name + '(' + ','.join(['uint256'] * len(args)) + ')'
                selector = evm['methodIdentifiers'][signature]
                data = '0x' + selector + ''.join(arg.to_bytes(32, 'big').hex() for arg in args)
                result = bytes.fromhex(rpc('eth_call', {
                    'from': sender, 'to': receipt['contractAddress'], 'data': data,
                }, 'latest')[2:])
                require(len(result) == 32, f'{name} did not return one word')
                return int.from_bytes(result, 'big')

            wide = 2**127 - 1
            for label, cash, units, carry, deposit, expected_added, expected_paid in (
                ('funded exact', 3, 3, 0, 2, 2, 2),
                ('funded one-unit loss with carry', 3, 2, 1, 2, 1, 1),
                ('funded zero deposit', 3, 2, 1, 0, 0, 0),
                ('empty first mint', 0, 0, 0, 2, 2 * SCALE, 2),
                ('empty zero deposit', 0, 0, 0, 0, 0, 0),
                ('funded wide products', wide, wide, 0, wide, wide, wide),
            ):
                net = cash * SCALE - carry
                added = call('mintUnits', deposit, units, net)
                require(added == expected_added, f'{label}: minted {added}, expected {expected_added}')
                paid = call('cashForUnits', cash + deposit, units + added, carry, added)
                require(paid == expected_paid, f'{label}: paid {paid}, expected {expected_paid}')
                print(f'{label}: added={added}, paid={paid}')
        finally:
            process.terminate()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc')
    parser.add_argument('--anvil', default='anvil')
    args = parser.parse_args()
    execute(args.anvil, bind_sources(args.solc))
