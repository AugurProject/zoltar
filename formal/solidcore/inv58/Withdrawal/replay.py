"""Replay the source-bound INV-58 withdrawal accounting proof."""

import argparse
import json
import os
from pathlib import Path
import posixpath
import re
import subprocess
import tempfile
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
BASELINE = 'df6eec285c595010382aa7bed1ec0fae2342bc06'
CONTRACTS = 'solidity/contracts/'
STATO = CONTRACTS + 'statoblast/'
ORACLE = STATO + 'openOracle/'
ESCROW = STATO + 'SharedPoolReportEscrow.sol'
OPEN_ORACLE = ORACLE + 'OpenOracle.sol'
REP = CONTRACTS + 'ReputationToken.sol'
ERC20 = CONTRACTS + 'ERC20.sol'
SAFE_OPS = CONTRACTS + 'SafeERC20Ops.sol'
SAFE_ORACLE = ORACLE + 'openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol'
CLAIM = (
    'Anyone may deliver a released report token to its sponsor. '
    'Only the sponsor may redirect the delivery. When one report token cannot be delivered, '
    'independently withdrawing the other preserves both its recipient restriction and the unwithdrawn claim.'
)
AUDIT = {
    'single_accounting': {'propext', 'Quot.sound'},
    'both_accounting': {'propext', 'Quot.sound'},
    'rejected_oracle': {'propext'},
    # Lean 4.36 core: Lean.Grind.instIsPreorderNat (Init.GrindInstances.Ring.Nat) adds Quot.sound; see README.
    'rejected_residual': {'propext', 'Quot.sound'},
    'single_rollback': set(),
    'batch_rollback': {'propext'},
    'sponsor_delivery_after_failed_batch': {'propext', 'Quot.sound'},
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def pinned(path):
    expected = subprocess.check_output(['git', 'show', f'{BASELINE}:{path}'], cwd=ROOT)
    actual = (ROOT / path).read_bytes()
    require(PR3.matches(path, expected, actual), f'Baseline drift: {path}')
    return actual


def check_catalogue():
    catalogue = pinned('docs/reference/invariants.html').decode()
    entries = re.findall(r'<details\b[^>]*\bid="inv-58"[^>]*>(.*?)</details>', catalogue, re.S)
    require(len(entries) == 1, 'Expected exactly one INV-58 entry')
    summary = re.findall(r'<summary>(.*?)</summary>', entries[0], re.S)
    require(summary == ['<code>INV-58</code><span class="invariant-title">Escrow delivery rights</span>'],
            'Changed INV-58 heading')
    properties = re.findall(r'<div class="invariant-property">(.*?)</div>', entries[0], re.S)
    require(properties == [CLAIM], 'Changed INV-58 required property')


def compile_sources(solc):
    sources = {}
    pending = [ESCROW]
    while pending:
        path = pending.pop()
        if path in sources:
            continue
        content = pinned(path).decode()
        if path.startswith(ORACLE):
            content = content.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.35;')
        sources[path] = content
        for target in re.findall(r"^\s*import\s+[^;]*?['\"]([^'\"]+)['\"]\s*;", content, re.M):
            if target.startswith('@openzeppelin/'):
                pending.append(ORACLE + 'openzeppelin/' + target.removeprefix('@openzeppelin/'))
            else:
                require(target.startswith('.'), f'Unexpected import path: {target}')
                pending.append(posixpath.normpath(posixpath.join(posixpath.dirname(path), target)))
    request = {
        'language': 'Solidity',
        'sources': {path: {'content': content} for path, content in sources.items()},
        'settings': {
            'remappings': [f'@openzeppelin/={ORACLE}openzeppelin/'],
            'outputSelection': {
                '*': {'': ['ast']},
                OPEN_ORACLE: {'OpenOracle': ['storageLayout']},
                REP: {'ReputationToken': ['storageLayout']},
            },
        },
    }
    result = json.loads(subprocess.check_output([solc, '--standard-json'], input=json.dumps(request), text=True))
    errors = [item['formattedMessage'] for item in result.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    require(result['sources'].keys() == sources.keys(), 'Unexpected compiler source closure')
    return sources, result


def walk(node):
    if isinstance(node, dict):
        if 'nodeType' in node:
            yield node
        for value in node.values():
            yield from walk(value)
    elif isinstance(node, list):
        for value in node:
            yield from walk(value)


def named(nodes, name, kind):
    matches = [node for node in nodes if node.get('name') == name and node['nodeType'] == kind]
    require(len(matches) == 1, f'Expected unique {kind} {name}')
    return matches[0]


def bind_source(sources, result):
    units = result['sources']
    contents = {entry['id']: sources[path].encode() for path, entry in units.items()}

    def syntax(node):
        start, length, file_id = map(int, node['src'].split(':'))
        source = contents[file_id][start:start + length].decode()
        return ' '.join(source.split())

    def members(path, name):
        return named(units[path]['ast']['nodes'], name, 'ContractDefinition')['nodes']

    def function(nodes, name):
        return named(nodes, name, 'FunctionDefinition')

    def body(nodes, name, *statements, refs=()):
        fn = function(nodes, name)
        require(not fn['modifiers'], f'Unexpected modifier on {name}')
        actual = [syntax(statement) for statement in fn['body']['statements']]
        require(actual == list(statements), f'Changed source statements in {name}: {actual}')
        for declaration in refs:
            require(any(node.get('referencedDeclaration') == declaration['id'] for node in walk(fn['body'])),
                    f'Missing {name} declaration reference to {declaration["name"]}')
        return fn

    def mapping(layout, declaration, keys):
        fields = [entry for entry in layout['storage'] if entry['astId'] == declaration['id']]
        require(len(fields) == 1 and fields[0]['offset'] == 0, f'Unbound mapping {declaration["name"]}')
        type_id = fields[0]['type']
        for key in keys:
            info = layout['types'][type_id]
            require(info['encoding'] == 'mapping' and info['key'] == key, 'Changed mapping key type')
            type_id = info['value']
        require(type_id == 't_uint256', 'Changed mapping word type')

    escrow = members(ESCROW, 'SharedPoolReportEscrow')
    oracle = members(OPEN_ORACLE, 'OpenOracle')
    local_safe = members(SAFE_OPS, 'SafeERC20Ops')
    oracle_safe = members(SAFE_ORACLE, 'SafeERC20')
    holder = named(oracle, 'tokenHolder', 'VariableDeclaration')
    mapping(result['contracts'][OPEN_ORACLE]['OpenOracle']['storageLayout'], holder, ['t_address', 't_address'])

    local_return = body(local_safe, '_callOptionalReturn',
                        "require(address(token).code.length > 0, 'SafeERC20Ops token address must contain contract code')",
                        '(bool success, bytes memory returnData) = address(token).call(callData)',
                        "require(success, 'SafeERC20Ops token call reverted')",
                        "if (returnData.length > 0) { require(abi.decode(returnData, (bool)), "
                        "'SafeERC20Ops token returned false from ERC20 call'); }")
    oracle_return = body(oracle_safe, '_callOptionalReturn',
                         'uint256 returnSize', 'uint256 returnValue',
                         "assembly ('memory-safe') { "
                         'let success := call(gas(), token, 0, add(data, 0x20), mload(data), 0, 0x20) // bubble errors '
                         'if iszero(success) { let ptr := mload(0x40) returndatacopy(ptr, 0, returndatasize()) '
                         'revert(ptr, returndatasize()) } returnSize := returndatasize() returnValue := mload(0) }',
                         'if (returnSize == 0 ? address(token).code.length == 0 : returnValue != 1) { '
                         'revert SafeERC20FailedOperation(address(token)); }')
    erc_interface = members(CONTRACTS + 'IERC20.sol', 'IERC20')
    oracle_interface = members(ORACLE + 'openzeppelin/contracts/token/ERC20/IERC20.sol', 'IERC20')
    escrow_adapter = body(local_safe, 'safeTransfer',
                          '_callOptionalReturn(token, abi.encodeCall(IERC20.transfer, (receiver, amount)))',
                          refs=(local_return, function(erc_interface, 'transfer')))
    oracle_adapter = body(oracle_safe, 'safeTransfer',
                          '_callOptionalReturn(token, abi.encodeCall(token.transfer, (to, value)))',
                          refs=(oracle_return, function(oracle_interface, 'transfer')))
    transfer = body(oracle, '_transferTokens',
                    'if (amount == 0) return;',
                    'if (from == address(this)) { IERC20(token).safeTransfer(to, amount); } '
                    'else { IERC20(token).safeTransferFrom(from, to, amount); }', refs=(oracle_adapter,))
    sentinel = named(oracle, 'ETH_SENTINEL', 'VariableDeclaration')
    require(syntax(sentinel['value']) == 'address(0)', 'Changed native token sentinel')
    withdraw = body(oracle, '_withdraw',
                    'if (to == address(0)) revert Errors.AddressCannotBeZero()',
                    'uint256 balance = tokenHolder[msg.sender][tokenToGet]',
                    'if (balance <= 1 || amount == 0) return 0',
                    'if (amount > balance - 1) amount = balance - 1',
                    'tokenHolder[msg.sender][tokenToGet] = balance - amount',
                    'sent = amount',
                    "if (tokenToGet == ETH_SENTINEL) { (bool success, ) = (to).call{ value: amount }(''); "
                    'if (!success) { revert Errors.EthTransferFailed(); } } else { '
                    '_transferTokens(tokenToGet, address(this), to, amount); }',
                    refs=(holder, sentinel, transfer))
    accesses = [syntax(node) for node in walk(withdraw['body']) if node['nodeType'] == 'IndexAccess'
                and node['baseExpression']['nodeType'] == 'IndexAccess'
                and node['baseExpression']['baseExpression'].get('referencedDeclaration') == holder['id']]
    require(accesses == ['tokenHolder[msg.sender][tokenToGet]'] * 2,
            'Withdrawal read and write must resolve to the same owner/token map')
    entry = body(oracle, 'withdrawTo', 'return _withdraw(tokenToGet, amount, to)', refs=(withdraw,))
    oracle_field = named(escrow, 'openOracle', 'VariableDeclaration')
    leg = body(escrow, '_withdrawTokenFunding',
               'openOracle.withdrawTo(address(token), type(uint256).max, recipient)',
               'uint256 balance = token.balanceOf(address(this))',
               'if (balance != 0) token.safeTransfer(recipient, balance)',
               refs=(entry, oracle_field, function(erc_interface, 'balanceOf'), escrow_adapter))
    fields = tuple(named(escrow, field, 'VariableDeclaration')
                   for field in ('sponsor', 'collateralToken', 'reputationToken'))
    constructor = function(escrow, '')
    require(constructor['kind'] == 'constructor', 'Expected escrow constructor')
    assignments = {syntax(node) for node in walk(constructor['body']) if node['nodeType'] == 'Assignment'
                   and node['leftHandSide'].get('referencedDeclaration')
                   in {field['id'] for field in (oracle_field, *fields)}}
    require(assignments == {'openOracle = _openOracle', 'sponsor = _sponsor',
                            'collateralToken = _collateralToken', 'reputationToken = _reputationToken'}
            and all(field['mutability'] == 'immutable' for field in (oracle_field, *fields)),
            'Changed escrow instance bindings')
    body(escrow, 'withdrawFunding', '_withdrawTokenFunding(collateralToken, sponsor)',
         '_withdrawTokenFunding(IERC20(address(reputationToken)), sponsor)', refs=(leg, *fields))
    body(escrow, 'withdrawTokenFunding',
         "require((msg.sender == sponsor || recipient == sponsor) && recipient != address(this) && "
         "(address(token) == address(collateralToken) || address(token) == address(reputationToken)), "
         "'Invalid funding withdrawal')",
         '_withdrawTokenFunding(token, recipient)', refs=(leg, *fields))

    # Resolve the selected REP instance's getter and transfer to the same storage mapping.
    erc20 = members(ERC20, 'ERC20')
    balances = named(erc20, '_balances', 'VariableDeclaration')
    mapping(result['contracts'][REP]['ReputationToken']['storageLayout'], balances, ['t_address'])
    getter = body(erc20, 'balanceOf', 'return _balances[account]', refs=(balances,))
    update = function(erc20, '_update')
    require([syntax(node) for node in walk(update['body']) if node['nodeType'] == 'IndexAccess'
             and node['baseExpression'].get('referencedDeclaration') == balances['id']]
            == ['_balances[from]', '_balances[from]', '_balances[to]'], 'Changed REP balance keys')
    require([syntax(node) for node in walk(update['body']) if node['nodeType'] == 'Assignment'
             and node['leftHandSide']['nodeType'] == 'IndexAccess']
            == ['_balances[from] = fromBalance - value', '_balances[to] += value'], 'Changed REP balance writes')
    internal = body(erc20, '_transfer',
                    "if (from == address(0)) { revert('ERC20 transfer sender must not be the zero address'); }",
                    "if (to == address(0)) { revert('ERC20 transfer receiver must not be the zero address'); }",
                    '_update(from, to, value)', refs=(update,))
    rep_transfer = body(erc20, 'transfer', 'address owner = msg.sender', '_transfer(owner, to, value)',
                        'return true', refs=(internal,))
    rep = named(units[REP]['ast']['nodes'], 'ReputationToken', 'ContractDefinition')
    contracts = {node['id']: node for unit in units.values() for node in unit['ast']['nodes']
                 if node['nodeType'] == 'ContractDefinition'}
    for fn in (getter, rep_transfer, internal, update):
        resolutions = [node['id'] for contract in rep['linearizedBaseContracts']
                       for node in contracts[contract]['nodes']
                       if node['nodeType'] == 'FunctionDefinition' and node['name'] == fn['name']
                       and node.get('implemented')]
        require(resolutions == [fn['id']], f'Unexpected REP dispatch for {fn["name"]}')


def check_lean(lean):
    base = pinned('formal/solidcore/inv58/Inv58.lean')
    with tempfile.TemporaryDirectory(prefix='inv58-withdrawal-') as directory:
        work = Path(directory)
        env = dict(os.environ, LEAN_PATH=str(work))
        (work / 'Inv58.lean').write_bytes(base)
        subprocess.run([lean, '-DwarningAsError=true', '-o', 'Inv58.olean', 'Inv58.lean'],
                       cwd=work, env=env, check=True, stdout=subprocess.PIPE)
        output = subprocess.check_output([lean, '-DwarningAsError=true', str(HERE / 'Accounting.lean')],
                                         cwd=work, env=env, text=True)
    reports = re.findall(
        r"^'Inv58\.Withdrawal\.(\w+)' (?:does not depend on any axioms|depends on axioms: \[(.*?)\])$",
        output, re.M)
    actual = {name: set(deps.split(', ')) if deps else set() for name, deps in reports}
    require(len(reports) == len(AUDIT) and actual == AUDIT, 'Unexpected withdrawal axiom reports:\n' + output)
    print(output, end='')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default='lean')
    parser.add_argument('--solc', default='solc')
    args = parser.parse_args()
    lean = str(Path(args.lean).resolve()) if '/' in args.lean else args.lean
    require(subprocess.check_output([lean, '--version'], text=True).startswith('Lean (version 4.36.0,'),
            'Expected Lean 4.36.0')
    require('Version: 0.8.35+commit.47b9dedd' in subprocess.check_output([args.solc, '--version'], text=True),
            'Expected solc 0.8.35')
    check_catalogue()
    bind_source(*compile_sources(args.solc))
    check_lean(lean)
    print(f'PASS: exact INV-58 catalogue, scoped Solidity correspondence and Lean examples at {BASELINE}')


if __name__ == '__main__':
    main()
