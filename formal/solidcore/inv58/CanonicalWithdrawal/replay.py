"""Check the canonical INV-58 withdrawal projection at its source baseline."""

import argparse
import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
BASELINE = 'd34bf4232f0e9e89f292bf1be529fa4435046077'
THEOREMS = {
    'dispatch_eq_send', 'leg_eq', 'single_success', 'single_rollback',
    'batch_success', 'batch_rollback', 'independent_after_rollback',
}


def withdrawal_dependency():
    spec = importlib.util.spec_from_file_location('withdrawal_replay', HERE.parent / 'Withdrawal/replay.py')
    module = importlib.util.module_from_spec(spec)
    sys.dont_write_bytecode = True
    spec.loader.exec_module(module)
    module.BASELINE = BASELINE
    module.pinned('formal/solidcore/inv58/Withdrawal/replay.py')
    return module


def check_installation(dependency):
    statoblast = dependency.STATO
    edges = {
        dependency.CONTRACTS + 'Zoltar.sol': (
            'new ReputationToken{salt: bytes32(uint256(childUniverseId))}(address(this))',
            'reputationToken: childReputationToken',
            'return universes[universeId].reputationToken;',
            'reputationToken: ReputationToken(address(_genesisReputationToken))',
        ),
        statoblast + 'factories/SecurityPoolFactory.sol': (
            'openOracle = _openOracle;',
            'zoltar = _zoltar;',
            'deploySharedPoolPriceFeed(openOracle, securityPoolPriorityFees[securityPool], securityPool, universeId, zoltar.getRepToken(universeId),',
            'sharedPriceFeeds[securityPool][universeId] = address(feed);',
        ),
        statoblast + 'factories/SharedPoolPriceFeedFactory.sol': (
            'sharedPriceFeedImplementations[msg.sender][securityPool]',
            'abi.encode(config, oracle, priorityFee, securityPoolFactory, securityPool)',
            'abi.encodePacked(universeId, address(reputationToken))',
            'deployClone(implementation, universeId, reputationToken,',
        ),
        statoblast + 'CreationCodeStorage.sol': (),
        statoblast + 'SecurityPoolBoundClones.sol': (
            'extcodecopy(address(), ptr, offset, 51)',
            'universe := shr(8, mload(ptr))',
            'token := shr(96, mload(add(ptr, 31)))',
            "hex'5af43d82803e903d91602b57fd5bf3', bindings",
        ),
        statoblast + 'SharedPoolPriceFeed.sol': (
            'securityPool = _securityPool;',
            'openOracle = _openOracle;',
            'collateralToken = ICollateralConfig(_securityPool).collateralToken();',
            '(, address token) = SecurityPoolBoundClones.universeBindings();',
            'escrow = new SharedPoolReportEscrow(sponsor, openOracle, collateralToken, rep, callbackGasLimit);',
            'parameters.token1 = address(collateralToken);',
            'parameters.token2 = address(rep);',
            'id = escrow.start{value: bounty}(parameters);',
        ),
        dependency.ESCROW: (
            'address public immutable feed;',
            'feed = msg.sender;',
        ),
        statoblast + 'SecurityPool.sol': (
            'collateralToken = origin.collateralToken;',
        ),
        dependency.ERC20: (
            "if (fromBalance < value) { revert('ERC20 transfer amount exceeds sender balance'); }",
            '_balances[from] = fromBalance - value;',
            '_balances[to] += value;',
            'emit Transfer(from, to, value);',
        ),
    }
    for path, fragments in edges.items():
        source = ' '.join(dependency.pinned(path).decode().split())
        for fragment in fragments:
            dependency.require(fragment in source, f'Missing reviewed source edge in {path}: {fragment}')


def check_weth(dependency, solc):
    path = dependency.STATO + 'WETH9.sol'
    source = dependency.pinned(path)
    request = {
        'language': 'Solidity',
        'sources': {path: {'content': source.decode()}},
        'settings': {'outputSelection': {'*': {'': ['ast'], 'WETH9': ['storageLayout']}}},
    }
    compiled = json.loads(subprocess.check_output([solc, '--standard-json'], input=json.dumps(request), text=True))
    errors = [item['formattedMessage'] for item in compiled.get('errors', []) if item['severity'] == 'error']
    dependency.require(not errors, '\n'.join(errors))
    contract = dependency.named(compiled['sources'][path]['ast']['nodes'], 'WETH9', 'ContractDefinition')
    members = contract['nodes']
    getter = dependency.named(members, 'balanceOf', 'VariableDeclaration')
    transfer = dependency.named(members, 'transfer', 'FunctionDefinition')
    transfer_from = dependency.named(members, 'transferFrom', 'FunctionDefinition')
    layout = compiled['contracts'][path]['WETH9']['storageLayout']
    fields = [entry for entry in layout['storage'] if entry['astId'] == getter['id']]
    dependency.require(getter['visibility'] == 'public' and len(fields) == 1, 'Expected WETH public balance mapping')
    mapping = layout['types'][fields[0]['type']]
    dependency.require((mapping['encoding'], mapping['key'], mapping['value']) ==
                       ('mapping', 't_address', 't_uint256'), 'Changed WETH balance type')

    def syntax(node):
        start, length, _ = map(int, node['src'].split(':'))
        return ' '.join(source[start:start + length].decode().split())

    dependency.require(not transfer['modifiers'] and not transfer_from['modifiers'], 'Changed WETH modifiers')
    def statements(function):
        return [syntax(node) for node in function['body']['statements']]

    dependency.require(statements(transfer) == ['return transferFrom(msg.sender, dst, wad)'],
                       'Changed WETH transfer dispatch')
    dependency.require(any(node.get('referencedDeclaration') == transfer_from['id']
                           for node in dependency.walk(transfer['body'])), 'Unbound WETH transferFrom dispatch')
    dependency.require(statements(transfer_from) == [
        'require(balanceOf[src] >= wad)',
        'if (src != msg.sender && allowance[src][msg.sender] != type(uint256).max) { '
        'require(allowance[src][msg.sender] >= wad); allowance[src][msg.sender] -= wad; }',
        'balanceOf[src] -= wad', 'balanceOf[dst] += wad', 'emit Transfer(src, dst, wad)', 'return true',
    ], 'Changed WETH transferFrom statements')
    accesses = [syntax(node) for node in dependency.walk(transfer_from['body'])
                if node['nodeType'] == 'IndexAccess'
                and node['baseExpression'].get('referencedDeclaration') == getter['id']]
    dependency.require(accesses == ['balanceOf[src]', 'balanceOf[src]', 'balanceOf[dst]'],
                       'WETH transfer accesses must resolve to its public balance mapping')


def check_lean(dependency, lean):
    with tempfile.TemporaryDirectory(prefix='inv58-canonical-') as directory:
        work = Path(directory)
        env = dict(os.environ, LEAN_PATH=str(work))
        for module, path in [('Inv58', 'Inv58.lean'), ('Accounting', 'Withdrawal/Accounting.lean')]:
            source = f'{module}.lean'
            (work / source).write_bytes(dependency.pinned(f'formal/solidcore/inv58/{path}'))
            subprocess.run([lean, '-DwarningAsError=true', '-o', f'{module}.olean', source],
                           cwd=work, env=env, stdout=subprocess.PIPE, check=True)
        source = work / 'Canonical.lean'
        source.write_bytes((HERE / source.name).read_bytes())
        output = subprocess.check_output([lean, '-DwarningAsError=true', source.name],
                                         cwd=work, env=env, text=True)
    reports = re.findall(r"^'Inv58\.CanonicalWithdrawal\.(\w+)' depends on axioms: \[(.*?)\]$", output, re.M)
    dependency.require(len(reports) == len(THEOREMS) and dict(reports) ==
                       dict.fromkeys(THEOREMS, 'propext, Quot.sound'), 'Unexpected Lean axiom reports:\n' + output)
    print(output, end='')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default='lean')
    parser.add_argument('--solc', default='solc')
    args = parser.parse_args()
    lean = str(Path(args.lean).resolve()) if '/' in args.lean else args.lean
    dependency = withdrawal_dependency()
    dependency.require(subprocess.check_output([lean, '--version'], text=True).startswith('Lean (version 4.36.0,'),
                       'Expected Lean 4.36.0')
    solc_version = subprocess.check_output([args.solc, '--version'], text=True)
    dependency.require('Version: 0.8.35+commit.47b9dedd' in solc_version, 'Expected solc 0.8.35')
    dependency.check_catalogue()
    dependency.bind_source(*dependency.compile_sources(args.solc))
    check_installation(dependency)
    check_weth(dependency, args.solc)
    check_lean(dependency, lean)
    print(f'PASS: canonical withdrawal source correspondence and examples at {BASELINE}')


if __name__ == '__main__':
    main()
