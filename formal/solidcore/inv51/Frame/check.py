"""Resolve auction writes and call boundaries against the pinned Solidity AST."""

from collections import Counter
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile

FRAME = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('inv51_dependency', FRAME.parent / 'check.py')
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)

CONTROLLER = 'SecurityPoolRepairAuction'
CONTROLLER_PATH = f'solidity/contracts/statoblast/{CONTROLLER}.sol'
PROJECTED = {
    'bidCount', 'root', 'bids.lots', 'bids.minimumAttoRepPerLot',
    'nodes.left', 'nodes.right', 'nodes.height', 'nodes.subtreeLots',
}
TREE_WRITES = {
    'submitBid': Counter({
        'bidCount': 1, 'bids.lots': 1, 'bids.minimumAttoRepPerLot': 1,
        'nodes.height': 1, 'nodes.subtreeLots': 1, 'root': 1,
    }),
    '_insert': Counter({'nodes.left': 2, 'nodes.right': 2}),
    '_refresh': Counter({'nodes.height': 1, 'nodes.subtreeLots': 1}),
    '_rotateLeft': Counter({'nodes.right': 1, 'nodes.left': 1}),
    '_rotateRight': Counter({'nodes.left': 1, 'nodes.right': 1}),
}
OTHER_WRITES = {
    'constructor': Counter({'controller': 1, 'collateralToken': 1}),
    'startRepairAuction': Counter(dict.fromkeys((
        'closesAt', 'lotAttoEth', 'targetLots', 'inventoryAttoRep',
        'maximumBidAttoRepPerLot', 'repGrid',
    ), 1)),
    'submitBid': Counter({
        'depositedAttoEth': 1, 'bids.bidder': 1, 'bids.settled': 1,
        'bids.feesRemoved': 1, 'bidderIds': 1,
    }),
    'finalizeUnopened': Counter({'finalized': 1}),
    'finalize': Counter({'clearing': 1, 'finalized': 1, 'withdrawnCollateral': 1}),
    'refundBid': Counter({'bids.settled': 1, 'withdrawnCollateral': 1}),
    'allocateAndRemoveFees': Counter({'nodes.pendingAttoEth': 1, 'bids.feesRemoved': 1}),
    '_pushFees': Counter({'nodes.pendingAttoEth': 3, 'nodes.ownedAttoEth': 1}),
    '_removeFees': Counter({'nodes.ownedAttoEth': 1, 'nodes.removedLots': 1}),
}


def walk(node):
    if isinstance(node, dict):
        if 'nodeType' in node:
            yield node
        for child in node.values():
            yield from walk(child)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


def compile_sources(solc):
    base.require('Version: 0.8.35+commit.47b9dedd' in subprocess.check_output(
        [solc, '--version'], text=True), 'Expected native solc 0.8.35+commit.47b9dedd')
    sources = {}
    todo = [base.ENTRY, CONTROLLER_PATH]
    while todo:
        path = todo.pop()
        if path in sources:
            continue
        source = base.pinned(path)
        sources[path] = {'content': source}
        for dependency in base.IMPORT.findall(source):
            base.require(dependency.startswith('.'), f'Unexpected import in {path}: {dependency}')
            todo.append((base.REPO / Path(path).parent / dependency).resolve()
                        .relative_to(base.REPO).as_posix())
    result = json.loads(subprocess.check_output(
        [solc, '--standard-json', '--no-import-callback'],
        input=json.dumps({
            'language': 'Solidity', 'sources': sources,
            'settings': {'outputSelection': {
                '*': {'': ['ast']},
                base.ENTRY: {'': ['ast'], base.CONTRACT: ['evm.methodIdentifiers']},
            }},
        }), text=True))
    errors = [item['formattedMessage'] for item in result.get('errors', [])
              if item['severity'] == 'error']
    base.require(not errors, '\n'.join(errors))
    return sources, result


def kind(node):
    return node['nodeType']


def call_type(expression):
    return expression['typeDescriptions']['typeIdentifier'].split('$_', 1)[0]


def contract(ast, name):
    owner, = [node for node in ast['nodes']
              if kind(node) == 'ContractDefinition' and node['name'] == name]
    base.require(owner['linearizedBaseContracts'] == [owner['id']], f'Inherited code in {name}')
    return owner


def routines(owner):
    return {node['name'] or node.get('kind'): node for node in owner['nodes']
            if kind(node) in ('FunctionDefinition', 'ModifierDefinition')}


def state_variables(owner):
    return {node['name']: node for node in owner['nodes']
            if kind(node) == 'VariableDeclaration' and node['stateVariable']}


def writes(owner, declarations):
    variables = state_variables(owner)
    base.require(all(node.get('value') is None for node in variables.values()),
                 'Unexpected engine state initializer')

    def address(expression, aliases):
        tag = kind(expression)
        if tag == 'Identifier':
            target = declarations.get(expression['referencedDeclaration'])
            base.require(target is not None, f'Unresolved lvalue: {expression}')
            if target['id'] in aliases:
                return aliases[target['id']]
            if target.get('stateVariable'):
                return target['name']
            base.require(target.get('storageLocation') != 'storage', 'Unresolved storage alias')
            return None
        if tag == 'IndexAccess':
            return address(expression['baseExpression'], aliases)
        if tag == 'MemberAccess':
            parent = address(expression['expression'], aliases)
            if parent is None:
                return None
            member = declarations.get(expression.get('referencedDeclaration'))
            base.require(member is not None and kind(member) == 'VariableDeclaration',
                         f'Unresolved member lvalue: {expression}')
            return f"{parent}.{member['name']}"
        raise SystemExit(f'Unhandled lvalue form: {tag}')

    def destinations(expression, aliases):
        if kind(expression) == 'TupleExpression':
            for item in expression['components']:
                if item is not None:
                    yield from destinations(item, aliases)
            return
        path = address(expression, aliases)
        if path is None:
            return
        if path == 'bids':
            # Indexed whole-Bid assignment writes each member. Mapping assignment
            # itself is rejected by solc.
            bid = declarations[variables['bids']['typeName']['valueType']['referencedDeclaration']]
            yield from (f"bids.{member['name']}" for member in bid['members'])
        else:
            base.require(path != 'nodes', 'Unclassified whole-node write')
            yield path

    census = {}
    for name, routine in routines(owner).items():
        aliases = {}
        direct = Counter()
        for node in walk(routine):
            tag = kind(node)
            if tag == 'VariableDeclaration' and node['storageLocation'] == 'storage':
                base.require(node['id'] in aliases, 'Storage reference outside local initializer')
            if tag == 'VariableDeclarationStatement':
                for local in node['declarations']:
                    if local is not None and local['storageLocation'] == 'storage':
                        base.require(len(node['declarations']) == 1 and node.get('initialValue'),
                                     'Unexpected storage alias declaration')
                        target = address(node['initialValue'], aliases)
                        base.require(target in ('nodes', 'bids'), 'Unexpected storage alias base')
                        aliases[local['id']] = target
            if tag == 'Assignment':
                lhs = node['leftHandSide']
                base.require(kind(lhs) != 'Identifier' or
                             lhs['referencedDeclaration'] not in aliases, 'Storage alias rebound')
                direct.update(destinations(lhs, aliases))
            if tag == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
                direct.update(destinations(node['subExpression'], aliases))
            if tag == 'FunctionCall' and call_type(node['expression']).startswith('t_function_array'):
                direct.update(destinations(node['expression']['expression'], aliases))
            base.require(tag != 'InlineAssembly', 'Unexpected engine assembly')
        if direct:
            census[name] = direct
    expected = {name: TREE_WRITES.get(name, Counter()) + OTHER_WRITES.get(name, Counter())
                for name in TREE_WRITES.keys() | OTHER_WRITES.keys()}
    base.require(census == expected, f'Unexpected resolved write census: {census}')
    return census


def closure(root, declarations, qualify):
    """Follow internal calls, including library overloads and modifiers."""
    todo = [root]
    seen = set()
    boundaries = set()
    harmless = {
        'require', 'metatype', 'event', 'arraypush', 'abiencodecall', 'abidecode',
    }
    # Pinned Math and panic helpers use only arithmetic, memory and revert.
    permitted_yul = {
        'add', 'and', 'div', 'eq', 'gt', 'iszero', 'lt', 'mod', 'mstore', 'mul', 'mulmod',
        'not', 'or', 'revert', 'shl', 'shr', 'sub', 'xor',
    }
    while todo:
        routine = todo.pop()
        if routine['id'] in seen:
            continue
        seen.add(routine['id'])
        for node in walk(routine):
            if kind(node) == 'YulFunctionCall':
                base.require(node['functionName']['name'] in permitted_yul,
                             f'Unexpected reachable Yul call: {node["functionName"]}')
            if kind(node) == 'ModifierInvocation':
                todo.append(declarations[node['modifierName']['referencedDeclaration']])
            if kind(node) != 'FunctionCall' or node['kind'] != 'functionCall':
                continue
            expr = node['expression']
            dispatch = call_type(expr).removeprefix('t_function_')
            target = declarations.get(expr.get('referencedDeclaration'))
            if dispatch.startswith('internal_'):
                base.require(target is not None and target.get('body'),
                             f'Unresolved internal call in {qualify[routine["id"]]}')
                todo.append(target)
            elif dispatch.startswith(('external_view', 'external_pure')):
                base.require(target is not None, 'Unresolved static call')
                boundaries.add((qualify[routine['id']], 'static', qualify[target['id']]))
            elif dispatch == 'barecall_payable':
                boundaries.add((qualify[routine['id']], 'ordinary', expr['memberName']))
            elif dispatch.rsplit('_', 1)[0] not in harmless:
                raise SystemExit(f'Unhandled call kind {dispatch} in {qualify[routine["id"]]}')
    return seen, boundaries


def check_controller(owner, engine, source, declarations):
    functions = routines(owner)
    variables = state_variables(owner)

    def text(node):
        start, length, _ = map(int, node['src'].split(':'))
        return ' '.join(source[start:start + length].decode().split())

    def statements(name):
        return [text(node) for node in functions[name]['body']['statements']]

    base.require(variables['engine']['mutability'] == 'immutable' and
                 'engine = new SecurityPoolUniformPriceRepairAuction(address(this), collateralToken)'
                 in statements('constructor'), 'Unexpected engine/controller wiring')
    base.require(statements('nonReentrant') == [
        "require(!entered, 'Collateral repair auction operation active')",
        'entered = true', '_', 'entered = false',
    ], 'Unexpected controller guard')
    base.require(statements('onlyCapital') == [
        "require(msg.sender == address(capital), 'Only auction capital')", '_',
    ], 'Unexpected capital guard')
    guarded = {
        name for name, routine in functions.items() if any(
            mod['modifierName']['referencedDeclaration'] == functions['nonReentrant']['id']
            for mod in routine.get('modifiers', []))
    }
    base.require(guarded == {'open', 'submitBid', 'finalize', 'refundBid'},
                 f'Unexpected guarded operations: {guarded}')
    engine_ids = {node['id'] for node in engine['nodes']}
    engine_var = variables['engine']['id']
    edges = {}
    for name, routine in functions.items():
        for node in walk(routine):
            if kind(node) != 'Identifier' or node['referencedDeclaration'] != engine_var:
                continue
            if name == 'constructor':
                continue
            members = [member for member in walk(routine)
                       if kind(member) == 'MemberAccess' and
                       member['expression'].get('id') == node['id']]
            if name == 'submitBid' and not members:
                casts = [cast for cast in walk(routine)
                         if kind(cast) == 'FunctionCall' and cast['kind'] == 'typeConversion'
                         and cast['arguments'] == [node] and text(cast) == 'address(engine)']
                base.require(len(casts) == 1, 'Unexpected engine address use')
                continue
            base.require(len(members) == 1, 'Engine reference escapes controller dispatch')
            target = members[0]['referencedDeclaration']
            base.require(target in engine_ids, 'Controller engine target unresolved')
            edges.setdefault(name, set()).add(declarations[target]['name'])
    base.require(edges == {
        'open': {'startRepairAuction', 'maximumBidAttoRepPerLot'},
        'submitBid': {'submitBid'},
        'finalize': {'finalize', 'finalizeUnopened'},
        'refundBid': {'refundBid'},
        'claimAndRemoveFees': {'allocateAndRemoveFees'},
        'previewBidFees': {'previewBidFees'},
        'bidPosition': {'bids', 'previewBid'},
    }, f'Unexpected controller-to-engine edges: {edges}')
    base.require(statements('claimAndRemoveFees') ==
                 ['return engine.allocateAndRemoveFees(bidId, addedAttoEth)'],
                 'Unexpected fee callback body')
    base.require([mod['modifierName']['referencedDeclaration']
                  for mod in functions['claimAndRemoveFees']['modifiers']] ==
                 [functions['onlyCapital']['id']], 'Unexpected fee callback modifier')
    # The pinned controller has no fallback and inherits only a bodyless interface.
    base.require(all(routine.get('kind') not in ('fallback', 'receive')
                     for routine in functions.values()), 'Unexpected fallback/receive')
    for node in walk(owner):
        base.require(kind(node) != 'InlineAssembly', 'Unexpected controller assembly')
        if kind(node) == 'FunctionCall' and node['kind'] == 'functionCall':
            base.require(not call_type(node['expression']).startswith('t_function_bare'),
                         'Unexpected low-level controller dispatch')


def source_check(solc):
    sources, compiled = compile_sources(solc)
    asts = {path: unit['ast'] for path, unit in compiled['sources'].items()}
    declarations = {node['id']: node for ast in asts.values() for node in walk(ast)
                    if 'id' in node}
    qualify = {node['id']: node['name'] for node in declarations.values()
               if 'name' in node}
    for node in declarations.values():
        if kind(node) == 'ContractDefinition':
            for member in node['nodes']:
                if 'name' in member:
                    qualify[member['id']] = f"{node['name']}.{member['name']}"

    engine = contract(asts[base.ENTRY], base.CONTRACT)
    controller, = [node for node in asts[CONTROLLER_PATH]['nodes']
                   if kind(node) == 'ContractDefinition' and node['name'] == CONTROLLER]
    base.require(all(declarations[parent]['contractKind'] == 'interface'
                     for parent in controller['linearizedBaseContracts'][1:]),
                 'Unexpected controller inherited implementation')
    check_controller(controller, engine, sources[CONTROLLER_PATH]['content'].encode(), declarations)

    functions = routines(engine)
    base.require(not {'fallback', 'receive'}.intersection(functions),
                 'Unexpected engine fallback/receive')
    variables = state_variables(engine)
    base.require(variables['controller']['mutability'] == 'immutable',
                 'Unexpected mutable engine controller')
    constructor = functions['constructor']
    parameter = constructor['parameters']['parameters'][0]
    initializer, = [node for node in walk(constructor)
                    if kind(node) == 'Assignment' and
                    node['leftHandSide'].get('referencedDeclaration') == variables['controller']['id']]
    base.require(initializer['rightHandSide']['referencedDeclaration'] == parameter['id'],
                 'Unexpected engine controller initialization')
    guard = functions['onlyController']
    guard_start, guard_length, _ = map(int, guard['body']['src'].split(':'))
    guard_text = sources[base.ENTRY]['content'].encode()[guard_start:guard_start + guard_length]
    base.require(b' '.join(guard_text.split()) ==
                 b"{ require(msg.sender == controller, 'Only the auction controller can perform this operation'); _; }",
                 'Unexpected engine controller guard')

    census = writes(engine, declarations)
    tree_writers = {functions[name]['id'] for name, destinations in census.items()
                    if PROJECTED.intersection(destinations)}
    public = {name for name, routine in functions.items()
              if routine.get('kind') == 'function' and routine['visibility'] in ('public', 'external')}
    getters = {name for name, node in state_variables(engine).items() if node['visibility'] == 'public'}
    selectors = compiled['contracts'][base.ENTRY][base.CONTRACT]['evm']['methodIdentifiers']
    base.require(len(selectors) == len(public | getters) and
                 {selector.split('(', 1)[0] for selector in selectors} == public | getters,
                 'Unaccounted engine selector')
    for name in sorted(public | {'constructor'}):
        routine = functions[name]
        reached, boundaries = closure(routine, declarations, qualify)
        expected = set()
        if name == 'submitBid':
            expected.add((qualify[routine['id']], 'static', 'IERC20.balanceOf'))
        if name in ('finalize', 'refundBid'):
            expected = {
                ('Collateral.send', 'static', 'IERC20.balanceOf'),
                ('SafeERC20Ops._callOptionalReturn', 'ordinary', 'call'),
            }
            base.require('abi.encodeCall(IERC20.transfer, (receiver, amount))' in
                         sources['solidity/contracts/SafeERC20Ops.sol']['content'],
                         'Unexpected token transfer encoding')
        base.require(boundaries == expected, f'Unexpected external paths for {name}: {boundaries}')
        base.require(reached & tree_writers == (tree_writers if name == 'submitBid' else set()),
                     f'Unexpected internal tree writers reachable from {name}')
        if routine.get('stateMutability') == 'nonpayable' and name != 'constructor':
            base.require([mod['modifierName']['referencedDeclaration']
                          for mod in routine['modifiers']] == [guard['id']],
                         f'Unguarded engine entry {name}')
    print(f'PASS: {len(sources)} pinned Solidity inputs, {len(selectors)} engine selectors, '
          f'{sum(sum(row.values()) for row in TREE_WRITES.values())} resolved projected field writes, '
          'internal closures and controller call edges', flush=True)


def proof_check(lean):
    base.require('version 4.36.0,' in subprocess.check_output([lean, '--version'], text=True),
                 'Expected Lean 4.36.0')
    source = (FRAME / 'Inv51Frame.lean').read_text()
    with tempfile.TemporaryDirectory(prefix='inv51-frame-') as directory:
        work = Path(directory)
        env = dict(os.environ, LEAN_PATH=str(work))
        for module in base.MODULES[:base.MODULES.index('History') + 1]:
            name = f'Inv51{module}'
            (work / f'{name}.lean').write_bytes((FRAME.parent / f'{name}.lean').read_bytes())
            subprocess.run([lean, '-o', f'{name}.olean', f'{name}.lean'],
                           cwd=work, env=env, check=True)
        (work / 'Inv51Frame.lean').write_text(source)
        result = subprocess.check_output([lean, 'Inv51Frame.lean'], cwd=work, env=env, text=True)
    for name in ('committed_frame', 'reverted_frame', 'reachable_after_frame'):
        lines = [line for line in result.splitlines() if line.startswith(f"'Inv51.Frame.{name}' ")]
        base.require(len(lines) == 1, f'Missing axiom audit: {name}')
        _, _, listed = lines[0].partition('depends on axioms: [')
        base.require((set(listed.removesuffix(']').split(', ')) - {''}) <= base.AXIOMS,
                     f'Unexpected axioms: {lines[0]}')
    print('PASS: frame theorems and axiom audits')


if __name__ == '__main__':
    source_check(os.environ.get('SOLC_035', 'solc'))
    proof_check(os.environ.get('LEAN', 'lean'))
