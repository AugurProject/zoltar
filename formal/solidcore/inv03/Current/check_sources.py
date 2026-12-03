"""Verify current INV-03 source bindings and compare the historical arithmetic declarations."""

import argparse
from hashlib import sha256
import json
from pathlib import Path
import subprocess

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
MODEL_REVISION = '38f48af05b523d5a243ad3d989e5c9ea49d6df85'
MATH = 'solidity/contracts/statoblast/SecurityPoolSettlementMath.sol'
HARNESS = 'solidity/contracts/test/statoblast/InvariantMathHarness.sol'
OZ = 'solidity/contracts/statoblast/openOracle/openzeppelin/contracts/utils/'
OZ_INPUTS = tuple(OZ + name for name in ('Panic.sol', 'math/Math.sol', 'math/SafeCast.sol'))
SOURCE_PINS = {
    'docs/reference/invariants.html': '14ed04900324bedc77bc9ae8da3debd3086f33adef1dcceeae2acd792f2cce4a',
    'solidity/contracts/statoblast/DelegateCall.sol': '841a764be1b4efb49b08736f940d36f6fe2b5d795484612c8a09fd5b523da0ba',
    'solidity/contracts/statoblast/OraclePriceMath.sol': '4c8cf1e659931cbaaf9239a798c549b1d4b872158cc77a06745f986d26d7aaf8',
    'solidity/contracts/statoblast/SecurityPoolFrozenHistory.sol': '8a83856324a81cba6dd08696169520d6dd1ba2e849affbd1f88328e5821dce48',
    'solidity/contracts/statoblast/SecurityPoolMaturityMap.sol': 'f8f1881a18c6addb28e9aaa309f7932c49afc38175e30f1f9305c75501d6090e',
    'solidity/contracts/statoblast/SecurityPoolPersistentMap.sol': '0d8f3ebd2ea8bf0e86319199a7b958fa76671aa9c867de519153c18bad59f489',
    'solidity/contracts/statoblast/SecurityPoolPurchase.sol': '92c3516f127c24c3e847cd4abf4fd687081b16d1b066d6f14f3d60d21f79c065',
    'solidity/contracts/statoblast/SecurityPoolQuestionMap.sol': 'c11c14cb22283f64d39bd838c5e2f7a113e4dedf0566f27b32e0c1edd0a8a199',
    'solidity/contracts/statoblast/SecurityPoolSettlementBook.sol': '17c315893ce514ef4dcd72e3dd261d59eba5fff195781b20c44434cde043c56f',
    'solidity/contracts/statoblast/SecurityPoolSettlementMath.sol': '5e013ad85f6d8b2bd38c0816bcc6a28a2305bbc8e86b7cd34ddf3fdb369a0b1a',
    'solidity/contracts/statoblast/SecurityPoolSettlementPricing.sol': '2f1b00fb9f0a5c4e326ae8451f01424d69c22c2c1a48a6166254f3a7124eaadd',
    'solidity/contracts/statoblast/SecurityPoolSettlementState.sol': 'e9428651b3dd7b28608ad5bfd1fb425331a067348a5063f1d8b8f3456a5cf2f1',
    'solidity/contracts/statoblast/SecurityPoolUtils.sol': '886f01f19c2c8e6d9ebeeb9ee60cf1b9c2538cd5861745a140d25fb8d5d638a7',
    'solidity/contracts/statoblast/openOracle/openzeppelin/contracts/utils/Panic.sol': '4132b91ab02ea72a4b34ce9173fff4404fb2e0907c8c4b2c1cb2cad0e83d7378',
    'solidity/contracts/statoblast/openOracle/openzeppelin/contracts/utils/math/Math.sol': 'e3bb32e1dd03ca8b55bdcdf76c8d7521657cd41d9677a7b92e9a7965fb859bbd',
    'solidity/contracts/statoblast/openOracle/openzeppelin/contracts/utils/math/SafeCast.sol': '1a53266434671d0e6b1c1bc1ff49f485950ee30fb35f31ac896050bf0952b7c0',
    'solidity/contracts/test/statoblast/InvariantMathHarness.sol': '46f7256f01ee5f913f0ec1012807c13a04ef2ab8f692ed0e8254e767b2fcfb3c',
    'solidity/contracts/trading/TwoWayConstantProductMath.sol': '44d01e64bd4c0168db179a8d346f7ab7dfb02b7e56c5b6445ee7425239dc1567',
}
DECLARATIONS = {
    'VariableDeclaration': ('LIMIT', 'SCALE'),
    'FunctionDefinition': ('feeBudget', 'netCash', 'rawValue'),
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def settlement_declarations(solc, sources):
    request = {
        'language': 'Solidity',
        'sources': {path: {'content': data.decode()} for path, data in sources.items()},
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json'], input=json.dumps(request), text=True, timeout=30))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    nodes = output['sources'][MATH]['ast']['nodes']
    libraries = [node for node in nodes if node['nodeType'] == 'ContractDefinition']
    require(len(libraries) == 1, 'Expected one settlement math library')
    library = libraries[0]
    require(library['name'] == 'SecurityPoolSettlementMath'
            and library['contractKind'] == 'library' and not library['baseContracts'],
            'Unexpected settlement math library scope')

    def source(node):
        start, length, _ = map(int, node['src'].split(':'))
        return sources[MATH][start:start + length]

    declarations = {'imports and pragma': [
        source(node) for node in nodes if node['nodeType'] in ('ImportDirective', 'PragmaDirective')
    ]}
    for kind, names in DECLARATIONS.items():
        for name in names:
            matches = [node for node in library['nodes'] if node.get('name') == name]
            require(len(matches) == 1 and matches[0]['nodeType'] == kind,
                    f'Expected one settlement math {kind}: {name}')
            declarations[name] = source(matches[0])
    return declarations


def check(solc, principal_bounds=False):
    version = subprocess.check_output([solc, '--version'], text=True, timeout=30)
    require('Version: 0.8.35+commit.47b9dedd.' in version, 'Expected native solc 0.8.35')
    current = {}
    if principal_bounds:
        # The source argument for the writer census uses this protocol revision.
        writers = [path for path in SOURCE_PINS if path.endswith('.sol')]
        writers += ['solidity/contracts/statoblast/SecurityPoolSettlement.sol',
                    'solidity/contracts/statoblast/SecurityPool.sol']
        subprocess.run(['git', 'diff', '--exit-code', '7f150772e8', '--', *writers],
                       cwd=REPO, check=True)
    for path, digest in SOURCE_PINS.items():
        if principal_bounds and not path.endswith('.sol'):
            continue
        data = (REPO / path).read_bytes()
        if not principal_bounds:
            require(sha256(data).hexdigest() == digest, f'Current source differs from binding: {path}')
        current[path] = data

    historical = {
        path: subprocess.check_output(['git', 'show', f'{MODEL_REVISION}:{path}'], cwd=REPO)
        for path in (MATH, HARNESS, *OZ_INPUTS)
    }
    for path in (HARNESS, *OZ_INPUTS):
        require(current[path] == historical[path], f'Historical source differs: {path}')
    math_inputs = (MATH, *OZ_INPUTS)
    old = settlement_declarations(solc, {path: historical[path] for path in math_inputs})
    new = settlement_declarations(solc, {path: current[path] for path in math_inputs})
    for name in old:
        require(old[name] == new[name], f'Historical settlement declaration differs: {name}')
    print('INV-03 current source pins and historical arithmetic declarations verified')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc-0.8.35')
    parser.add_argument('--principal-bounds', action='store_true',
                        help='check the Solidity revision used for the question principal induction')
    args = parser.parse_args()
    check(args.solc, args.principal_bounds)
