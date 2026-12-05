"""Check the exact factory and supply-write catalogue against pinned solc ASTs."""

from collections import Counter
import hashlib
import json
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'Current'))
from bind import ERC20, ROOT, TOKEN, ZOLTAR, bind, named, require, walk


def executable_nodes(member):
    return walk([member.get('modifiers'), member.get('body')])


def registry_token_writes(zoltar, registry, token_field):
    """Resolve registry-rooted lvalues through Solidity local storage pointers."""
    bodies = [
        (f"Zoltar.{member['name'] or member['kind']}", list(executable_nodes(member)))
        for member in zoltar['nodes']
        if member['nodeType'] in ('FunctionDefinition', 'ModifierDefinition')
    ]
    state = {n['id'] for n in zoltar['nodes'] if n['nodeType'] == 'VariableDeclaration'}
    aliases = {}
    bindings = []
    writes = []
    for label, nodes in bodies:
        for node in nodes:
            kind = node['nodeType']
            require(kind != 'InlineAssembly', 'Assembly in registry write scope')
            if kind == 'VariableDeclarationStatement':
                for declaration in node['declarations']:
                    if declaration and declaration['storageLocation'] == 'storage':
                        require(len(node['declarations']) == 1, 'Unsupported tuple storage alias')
                        alias = declaration['id']
                        aliases[alias] = set()
                        if 'initialValue' in node:
                            bindings.append((alias, node['initialValue']))
            elif kind == 'Assignment':
                writes.append((label, node['operator'], node['leftHandSide'], node['rightHandSide']))
            elif kind == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
                writes.append((label, node['operator'], node['subExpression'], None))

    def paths(expr):
        kind = expr['nodeType']
        if kind == 'Identifier':
            declaration = expr.get('referencedDeclaration')
            if declaration in aliases:
                return aliases[declaration]
            if declaration in state:
                return {(declaration, None)}
        elif kind == 'IndexAccess':
            return paths(expr['baseExpression'])
        elif kind == 'MemberAccess':
            return {(root, field if field is not None else expr['referencedDeclaration'])
                    for root, field in paths(expr['expression'])}
        elif kind == 'Conditional':
            return paths(expr['trueExpression']) | paths(expr['falseExpression'])
        require(False, f'Unresolved registry storage alias: {expr["src"]}')

    def lvalues(expr):
        if expr['nodeType'] == 'TupleExpression':
            for component in expr['components']:
                if component is not None:
                    yield from lvalues(component)
        else:
            yield expr

    mutations = []
    for label, operator, lhs, rhs in writes:
        for expr in lvalues(lhs):
            alias = expr.get('referencedDeclaration') if expr['nodeType'] == 'Identifier' else None
            if alias in aliases and operator == '=':
                require(lhs is expr, 'Unsupported tuple storage alias reassignment')
                bindings.append((alias, rhs))
            else:
                mutations.append((label, operator, expr))

    # Join possible roots across control flow and follow chains of aliases.
    changed = True
    while changed:
        changed = False
        for alias, expr in bindings:
            roots = paths(expr) - aliases[alias]
            if roots:
                aliases[alias].update(roots)
                changed = True
    require(all(aliases.values()), 'Unresolved registry storage alias binding')

    def writes_token(expr):
        kind = expr['nodeType']
        if kind == 'Identifier':
            return expr.get('referencedDeclaration') == registry
        if kind in ('IndexAccess', 'MemberAccess'):
            # Ignore ordinary memory/calldata lvalues. Struct fields on storage
            # pointers and direct registry row writes have a storage base.
            base = expr['baseExpression'] if kind == 'IndexAccess' else expr['expression']
            base_type = base.get('typeDescriptions', {}).get('typeString', '')
            if ' storage' in base_type:
                return any(root == registry and field in (None, token_field)
                           for root, field in paths(expr))
        return False

    return Counter((label, operator) for label, operator, expr in mutations if writes_token(expr))


def check(solc, selectors, catalogue):
    bind(solc, selectors)
    pins = Path(__file__).resolve().parent.parent / 'Current' / 'sources.sha256'
    sources = {}
    for digest, path in (line.split() for line in pins.read_text().splitlines()):
        content = (ROOT / path).read_bytes()
        require(hashlib.sha256(content).hexdigest() == digest, f'Reviewed source drift: {path}')
        sources[path] = {'content': content.decode()}
    result = json.loads(subprocess.check_output([solc, '--standard-json'], input=json.dumps({
        'language': 'Solidity',
        'sources': sources,
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }), text=True))
    for issue in result.get('errors', []):
        require(issue['severity'] != 'error', issue['formattedMessage'])
    require(set(result['sources']) == set(sources), 'Source closure drift')
    units = {p: obj['ast']['nodes'] for p, obj in result['sources'].items()}
    for unit in units.values():
        for node in walk(unit):
            if node['nodeType'] in ('FunctionDefinition', 'ModifierDefinition'):
                require(all(p['storageLocation'] != 'storage' for p in node['parameters']['parameters']),
                        'Storage reference parameter escapes registry write census')
    zoltar = named(units[ZOLTAR], 'Zoltar', 'ContractDefinition')
    token = named(units[TOKEN], 'ReputationToken', 'ContractDefinition')
    erc20 = named(units[ERC20], 'ERC20', 'ContractDefinition')
    functions = [
        (f"{contract['name']}.{fn['name'] or fn['kind']}", fn)
        for unit in units.values() for contract in walk(unit)
        if contract['nodeType'] == 'ContractDefinition'
        for fn in contract['nodes'] if fn['nodeType'] in ('FunctionDefinition', 'ModifierDefinition')
    ]

    functions.extend((f"{path}.{node['name']}", node)
                     for path, unit in units.items() for node in unit
                     if node['nodeType'] == 'FunctionDefinition')

    def identifier(expr, declaration):
        return expr.get('nodeType') == 'Identifier' and expr.get('referencedDeclaration') == declaration

    def function(contract, name):
        return named(contract['nodes'], name, 'FunctionDefinition')

    def variable(contract, name):
        return named(contract['nodes'], name, 'VariableDeclaration')['id']

    def references(tree, declaration):
        return any(n.get('referencedDeclaration') == declaration for n in walk(tree))

    def calls(contract, name):
        target = function(contract, name)['id']
        direct = Counter()
        for label, fn in functions:
            nodes = list(executable_nodes(fn))
            callees = {n['expression']['id'] for n in nodes if n['nodeType'] == 'FunctionCall'}
            for node in nodes:
                if node.get('referencedDeclaration') == target:
                    require(node['id'] in callees, f'Indirect reference to {name} in {label}')
                    direct[label] += 1
        return direct

    def writes(field):
        return Counter(
            (label, n['operator']) for label, fn in functions for n in executable_nodes(fn)
            if ((n['nodeType'] == 'Assignment' and references(n['leftHandSide'], field)) or
                (n['nodeType'] == 'UnaryOperation' and n['operator'] in ('++', '--', 'delete') and
                 references(n['subExpression'], field)))
        )

    owner_guard = named(token['nodes'], 'isZoltar', 'ModifierDefinition')['id']
    for entry in ('initialize', 'mint', 'burn'):
        modifiers = function(token, entry)['modifiers']
        require([m['modifierName']['referencedDeclaration'] for m in modifiers] == [owner_guard],
                f'{entry} owner guard drift')

    burn_sites = ('forkUniverse', 'burnRep', 'addRepToMigrationBalance')
    expected_calls = [
        (token, 'initialize', {'Zoltar.deployChild': 1}),
        (token, 'mint', {'Zoltar.splitMigrationRep': 1}),
        (token, 'burn', {'Zoltar._burnRep': 1}),
        (zoltar, 'deployChild', {'Zoltar.splitMigrationRep': 1}),
        (zoltar, 'splitMigrationRep', {'Zoltar.prepareAndSplitMigrationRep': 1}),
        (zoltar, 'addRepToMigrationBalance', {'Zoltar.prepareAndSplitMigrationRep': 1}),
        (zoltar, '_burnRep', {f'Zoltar.{site}': 1 for site in burn_sites}),
        (zoltar, 'getChildUniverseId', {'Zoltar.deployChild': 1, 'Zoltar.splitMigrationRep': 1, 'Zoltar.getDeployedChildUniverses': 1}),
    ]
    for contract, name, expected in expected_calls:
        actual = calls(contract, name)
        require(actual == expected, f'{name} call catalogue drift: {actual}')

    registry = variable(zoltar, 'universes')
    universe = named(zoltar['nodes'], 'Universe', 'StructDefinition')
    token_field = named(universe['members'], 'reputationToken', 'VariableDeclaration')['id']
    expected_registry = {('Zoltar.constructor', '='): 1, ('Zoltar.deployChild', '='): 1}
    actual_registry = registry_token_writes(zoltar, registry, token_field)
    require(actual_registry == expected_registry, f'Registry token write catalogue drift: {actual_registry}')

    snapshot = variable(zoltar, 'childUniverseTheoreticalSupplySnapshotsAttoRep')
    expected_writes = [
        (variable(token, 'zoltar'), {('ReputationToken.constructor', '='): 1}),
        (snapshot, {('Zoltar.forkUniverse', '='): 1}),
        (variable(token, 'totalTheoreticalSupplyAttoRep'),
         {('ReputationToken.initialize', '='): 1, ('ReputationToken.burn', '-='): 1}),
        (variable(erc20, '_totalSupply'), {('ERC20._update', '+='): 1, ('ERC20._update', '-='): 1}),
    ]
    for field, expected in expected_writes:
        actual = writes(field)
        require(actual == expected, f'Write catalogue drift for {expected}: {actual}')

    initializer = function(token, 'initialize')
    cap_field = variable(token, 'totalTheoreticalSupplyAttoRep')
    cap_parameter = initializer['parameters']['parameters'][1]['id']
    cap_writes = [node for node in executable_nodes(initializer)
                  if node['nodeType'] == 'Assignment' and identifier(node['leftHandSide'], cap_field)]
    require(len(cap_writes) == 1 and identifier(cap_writes[0]['rightHandSide'], cap_parameter),
            'Initializer supply assignment drift')

    deployment = function(zoltar, 'deployChild')
    parent_key = deployment['parameters']['parameters'][0]['id']
    deploy = deployment['body']['statements']
    local_key = deploy[3]['declarations'][0]['id']
    local_token = deploy[5]['declarations'][0]['id']
    local_snapshot = deploy[6]['declarations'][0]['id']
    snapshot_read = deploy[6]['initialValue']
    require(snapshot_read['nodeType'] == 'IndexAccess' and
            identifier(snapshot_read['baseExpression'], snapshot) and
            identifier(snapshot_read['indexExpression'], parent_key),
            'Parent snapshot mapping read drift')
    init = deploy[8]['expression']
    expected_args = [local_key, local_snapshot, deploy[7]['declarations'][0]['id']]
    require(init['nodeType'] == 'FunctionCall' and init['names'] == [] and
            init['expression'].get('referencedDeclaration') == function(token, 'initialize')['id'] and
            identifier(init['expression']['expression'], local_token) and
            len(init['arguments']) == len(expected_args) and
            all(identifier(arg, decl) for arg, decl in zip(init['arguments'], expected_args)),
            'Initializer receiver or arguments drift')
    creation = deploy[5]['initialValue']
    constructor_arg, = creation['arguments']
    recipient, = constructor_arg['arguments']
    require(recipient['nodeType'] == 'Identifier' and recipient['name'] == 'this' and
            constructor_arg['expression']['typeName']['name'] == 'address',
            'Constructor owner must be address(this)')
    require(references(deploy[4], registry) and references(deploy[4], local_key) and
            references(deploy[5], local_key) and references(deploy[6], snapshot) and
            references(deploy[8], local_snapshot) and references(deploy[8], local_key) and
            references(deploy[10], registry) and references(deploy[10], local_key) and
            references(deploy[10], local_token), 'Deployment operands drift')

    def selected_row(row, local_key):
        if row.get('nodeType') != 'IndexAccess':
            return False
        mapping, key = row['baseExpression'], row['indexExpression']
        return (mapping['nodeType'] == 'Identifier' and mapping.get('referencedDeclaration') == registry and
                key['nodeType'] == 'Identifier' and key.get('referencedDeclaration') == local_key)

    install = deploy[10]['expression']
    require(install['nodeType'] == 'Assignment' and install['operator'] == '=' and
            selected_row(install['leftHandSide'], local_key),
            'Installation key differs from the derived child key')

    row_value = install['rightHandSide']
    field_names = row_value.get('names', [])
    require(row_value.get('kind') == 'structConstructorCall' and
            row_value['expression'].get('referencedDeclaration') == universe['id'] and
            field_names.count('reputationToken') == 1 and
            identifier(row_value['arguments'][field_names.index('reputationToken')], local_token),
            'Installed child token field drift')

    loop = function(zoltar, 'splitMigrationRep')['body']['statements'][-1]
    require(loop['nodeType'] == 'ForStatement', 'Missing split iteration')
    iteration = loop['body']['statements']
    branch = iteration[2]
    local_key = iteration[1]['declarations'][0]['id']
    mint = iteration[6]['expression']
    def selected_token(expr):
        if expr.get('nodeType') != 'MemberAccess' or expr.get('referencedDeclaration') != token_field:
            return False
        return selected_row(expr['expression'], local_key)

    condition = branch['condition']
    vacant = condition['rightExpression']
    require(vacant.get('kind') == 'typeConversion' and
            vacant['expression'].get('typeName', {}).get('name') == 'address' and
            len(vacant['arguments']) == 1 and vacant['arguments'][0].get('kind') == 'number' and
            int(vacant['arguments'][0]['value'], 0) == 0,
            'Split vacancy comparison is not against address zero')
    require(branch['nodeType'] == 'IfStatement' and branch.get('falseBody') is None and
            condition.get('operator') == '==' and
            selected_token(condition['leftExpression']['arguments'][0]) and
            references(branch['trueBody'], function(zoltar, 'deployChild')['id']) and
            mint['expression'].get('referencedDeclaration') == function(token, 'mint')['id'] and
            selected_token(mint['expression']['expression']),
            'First/reused split does not mint through the tested registry key')

    catalogue.write_text(
        'namespace Inv39.FactoryHistory\n'
        'inductive DeploySite where\n  | standalone\n  | splitIteration\n\n'
        'inductive BurnSite where\n' +
        ''.join(f'  | {site}\n' for site in burn_sites) +
        'end Inv39.FactoryHistory\n'
    )
    print('Bound exact factory call sites, registry/snapshot assignments, and four token supply writes')


if __name__ == '__main__':
    check(sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3]))
