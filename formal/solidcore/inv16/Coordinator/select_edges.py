"""Check the compiler-resolved Coordinator slice and emit its literals for Lean."""

import argparse
import json
from pathlib import Path
import subprocess


BASELINE = '348eed4c77022d0a0bc7350e4575b24e36e26830'


def require(condition, label):
    if not condition:
        raise ValueError(f'Coordinator AST mismatch: {label}')


def named(nodes, name, kind):
    matches = [node for node in nodes if node.get('name') == name and node['nodeType'] == kind]
    require(len(matches) == 1, name)
    return matches[0]


def ref(node, declaration):
    require(node.get('referencedDeclaration') == declaration['id'], declaration['name'])


def call(node, receiver, target):
    require(node['nodeType'] == 'FunctionCall', target['name'])
    member = node['expression']
    ref(member, target)
    base = member['expression']
    # A receiver is a storage variable, or (main) a zero-argument getter such as `zoltar()`.
    if receiver['nodeType'] == 'FunctionDefinition':
        require(base['nodeType'] == 'FunctionCall' and not base['arguments'], receiver['name'])
        base = base['expression']
    ref(base, receiver)
    return node['arguments']


def assignment(statement):
    node = statement['expression']
    require(node['nodeType'] == 'Assignment' and node['operator'] == '=', 'assignment')
    return node['leftHandSide'], node['rightHandSide']


def literal(node, kind):
    require(node['nodeType'] == 'Literal' and node['kind'] == kind, kind)
    return int(node['value']) if kind == 'number' else node['value']


def binary(node, operator):
    require(node['nodeType'] == 'BinaryOperation' and node['operator'] == operator, operator)
    require(node['commonType']['typeString'] == 'uint256', f'{operator} word width')
    return node['leftExpression'], node['rightExpression']


def select(output, profile):
    def contract(path, name, kind='ContractDefinition'):
        path = f'contracts/{path}.sol'
        blob = subprocess.check_output(['git', 'show', f'{BASELINE}:solidity/{path}'])
        current = Path('solidity', path).read_bytes()
        require(current == blob and profile[path].encode() == current, path)
        return named(output['sources'][path]['ast']['nodes'], name, kind)['nodes']

    def check_root(node, index):
        ref(node, fixed_root)
        mapping = node['expression']
        require(mapping['nodeType'] == 'IndexAccess', 'root mapping access')
        ref(mapping['baseExpression'], branches)
        ref(mapping['indexExpression'], index)

    coordinator = contract('statoblast/SecurityPoolForkCoordinator', 'SecurityPoolForkCoordinator')
    zoltar = contract('Zoltar', 'Zoltar')
    question_map = contract('statoblast/SecurityPoolQuestionMap', 'SecurityPoolQuestionMap')
    outcomes = contract('statoblast/BinaryOutcomes', 'BinaryOutcomes')

    tree = named(coordinator, 'fixedTree', 'VariableDeclaration')
    branches = named(coordinator, 'branches', 'VariableDeclaration')
    fixed_root = named(named(coordinator, 'Branch', 'StructDefinition')['members'],
                       'fixedRoot', 'VariableDeclaration')
    # Historical coordinators store Zoltar; main binds it as clone word 1 behind `zoltar()`.
    candidates = [node for node in coordinator if node.get('name') == 'zoltar'
                  and node['nodeType'] in ('VariableDeclaration', 'FunctionDefinition')]
    require(len(candidates) == 1, 'zoltar')
    zoltar_state = candidates[0]
    if zoltar_state['nodeType'] == 'FunctionDefinition':
        result, = zoltar_state['body']['statements']
        cast = result['expression']
        require(result['nodeType'] == 'Return' and cast['kind'] == 'typeConversion', 'zoltar getter')
        word, = cast['arguments']
        require(word['expression'].get('memberName') == 'boundAddress'
                and word['arguments'][0].get('value') == '1', 'zoltar clone word')
    get = named(question_map, 'get', 'FunctionDefinition')
    setter = named(question_map, 'set', 'FunctionDefinition')
    prepare = named(coordinator, '_prepare', 'FunctionDefinition')
    parent, outcome = prepare['parameters']['parameters']
    child, = prepare['returnParameters']['parameters']
    statements = prepare['body']['statements']

    child_lhs, child_call = assignment(statements[0])
    ref(child_lhs, child)
    child_parent, child_outcome = call(child_call, zoltar_state,
                                      named(zoltar, 'getChildUniverseId', 'FunctionDefinition'))
    ref(child_parent, parent)
    ref(child_outcome, outcome)
    branch, = statements[1]['declarations']
    require(branch['storageLocation'] == 'storage', 'child branch storage alias')
    mapping = statements[1]['initialValue']
    require(mapping['nodeType'] == 'IndexAccess', 'child branch index')
    ref(mapping['baseExpression'], branches)
    ref(mapping['indexExpression'], child)

    read_root, read_question, guard, assign_root = statements[-4:]
    root, = read_root['declarations']
    check_root(read_root['initialValue'], parent)
    question_call = read_question['initialValue']
    universes = named(zoltar, 'universes', 'VariableDeclaration')
    require(universes['visibility'] == 'public', 'universes getter')
    question_parent, = call(question_call, zoltar_state, universes)
    ref(question_parent, parent)
    universe = named(zoltar, 'Universe', 'StructDefinition')
    ref(universes['typeName']['valueType']['pathNode'], universe)
    members = universe['members']
    question_slot = members.index(named(members, 'forkQuestionId', 'VariableDeclaration'))
    declarations = read_question['declarations']
    require(len(declarations) == len(members), 'universes tuple arity')
    require([i for i, d in enumerate(declarations) if d is not None] == [question_slot],
            'forkQuestionId tuple selection')
    question = declarations[question_slot]
    require(root['typeDescriptions']['typeString'] == 'uint64', 'root width')
    require(question['typeDescriptions']['typeString'] == 'uint256', 'question width')

    require(guard['nodeType'] == 'IfStatement' and guard.get('falseBody') is None, 'write guard')
    get_call, missing = binary(guard['condition'], '==')
    get_root, get_question = call(get_call, tree, get)
    ref(get_root, root)
    ref(get_question, question)
    write, = guard['trueBody']['statements']
    write_root, set_call = assignment(write)
    ref(write_root, root)
    set_root, set_question, encoded = call(set_call, tree, setter)
    ref(set_root, root)
    ref(set_question, question)
    raw, increment = binary(encoded, '+')
    ref(raw, outcome)
    child_root, selected_root = assignment(assign_root)
    ref(child_root, fixed_root)
    ref(child_root['expression'], branch)
    ref(selected_root, root)

    public = named(coordinator, 'inheritedFixedOutcome', 'FunctionDefinition')
    require(public['visibility'] == 'external' and public['stateMutability'] == 'view'
            and not public['modifiers'], 'public view')
    require([p['typeDescriptions']['typeString'] for p in public['returnParameters']['parameters']]
            == ['bool', 'uint256'], 'public return tuple')
    universe_id, question_id = public['parameters']['parameters']
    read, result = public['body']['statements']
    word, = read['declarations']
    public_root, public_question = call(read['initialValue'], tree, get)
    check_root(public_root, universe_id)
    ref(public_question, question_id)
    decode = result['expression']
    require(result['nodeType'] == 'Return' and decode['nodeType'] == 'Conditional', 'public return')
    decoded_word, sentinel = binary(decode['condition'], '==')
    ref(decoded_word, word)
    absent_flag, absent_value = decode['trueExpression']['components']
    fixed_flag, fixed_value = decode['falseExpression']['components']
    require(absent_value['kind'] == 'typeConversion'
            and absent_value['typeDescriptions']['typeString'] == 'uint256', 'absent value cast')
    absent, = absent_value['arguments']
    decoded_word, decrement = binary(fixed_value, '-')
    ref(decoded_word, word)

    enum = named(outcomes, 'BinaryOutcome', 'EnumDefinition')['members']
    return {
        'missing': literal(missing, 'number'),
        'increment': literal(increment, 'number'),
        'sentinel': literal(sentinel, 'number'),
        'absentFlag': literal(absent_flag, 'bool'),
        'absentValue': literal(absent, 'number'),
        'fixedFlag': literal(fixed_flag, 'bool'),
        'decrement': literal(decrement, 'number'),
        'invalid': enum.index(named(enum, 'Invalid', 'EnumValue')),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('solc')
    parser.add_argument('profile', type=Path)
    parser.add_argument('build', type=Path)
    args = parser.parse_args()
    version = subprocess.check_output([args.solc, '--version'], text=True)
    # The historical coordinator is analyzed with 0.8.35; main sources with 0.8.39.
    require('0.8.35+commit.47b9dedd' in version or '0.8.39+commit.ce47f2c8' in version, 'compiler version')
    profile = json.loads(args.profile.read_text())
    request = {
        'language': 'Solidity',
        'sources': {path: {'content': source} for path, source in profile.items()},
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(subprocess.check_output(
        [args.solc, '--standard-json'], input=json.dumps(request), text=True,
    ))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    if errors:
        raise ValueError('\n'.join(errors))
    (args.build / 'ast.json').write_text(json.dumps(output))
    values = select(output, profile)
    lines = ['namespace Inv16CoordinatorEdges']
    for name, value in values.items():
        lean_type = 'Nat' if isinstance(value, int) else 'Bool'
        lines.append(f'def {name} : {lean_type} := {value}')
    lines.append('end Inv16CoordinatorEdges')
    (args.build / 'Inv16CoordinatorEdges.lean').write_text('\n'.join(lines) + '\n')
    print(f'Coordinator AST edge selection passed at {BASELINE}')


if __name__ == '__main__':
    main()
