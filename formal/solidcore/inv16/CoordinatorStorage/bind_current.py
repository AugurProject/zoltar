"""Bind the current coordinator call sites and storage layout to Lean."""

import argparse
import json
from pathlib import Path
import subprocess
import sys

SIBLINGS = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(SIBLINGS / sibling) for sibling in ('Coordinator', 'Getter')]
from select_edges import call, named, ref, require
import select_edges
import bind as getter_binding

BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
COORDINATOR = 'contracts/statoblast/SecurityPoolForkCoordinator.sol'
FORKER = 'contracts/statoblast/QuestionForker.sol'
INTERFACE = 'contracts/statoblast/interfaces/ISecurityPoolForkCoordinator.sol'
ZOLTAR = 'contracts/Zoltar.sol'
UNIVERSE_IDS = 'contracts/UniverseIds.sol'


def contract(output, path, name, kind='ContractDefinition'):
    return named(output['sources'][path]['ast']['nodes'], name, kind)['nodes']


def pin(path, sources):
    blob = subprocess.check_output(['git', 'show', f'{BASELINE}:solidity/{path}'])
    require(blob == Path('solidity', path).read_bytes() == sources[path].encode(), path)


def types(parameters):
    return [parameter['typeDescriptions']['typeString'] for parameter in parameters]


def signature(function, inputs, outputs, visibility, mutability):
    require(function['visibility'] == visibility and function['stateMutability'] == mutability
            and not function['modifiers'], function['name'])
    require(types(function['parameters']['parameters']) == inputs
            and types(function['returnParameters']['parameters']) == outputs, function['name'])


def bind_consumer(output, sources, coordinator):
    """Main has no pool wrapper: the question forker reads the coordinator's public getter
    through the pool's fork-coordinator interface, forwarding the ledger's universe and question."""
    pin(FORKER, sources)
    pin(INTERFACE, sources)
    interface_unit = output['sources'][INTERFACE]['ast']['nodes']
    interface_decl = named(interface_unit, 'ISecurityPoolForkCoordinator', 'ContractDefinition')
    target = named(interface_decl['nodes'], 'inheritedFixedOutcome', 'FunctionDefinition')
    view = named(coordinator, 'inheritedFixedOutcome', 'FunctionDefinition')
    for function in (target, view):
        signature(function, ['uint248', 'uint256'], ['bool', 'uint256'], 'external', 'view')
    coordinator_decl = named(output['sources'][COORDINATOR]['ast']['nodes'],
                             'SecurityPoolForkCoordinator', 'ContractDefinition')
    require([base['baseName']['referencedDeclaration'] for base in coordinator_decl['baseContracts']]
            == [interface_decl['id']], 'coordinator implements the fork-coordinator interface')
    helper = named(contract(output, FORKER, 'QuestionForker'), '_inheritedFixedOutcome', 'FunctionDefinition')
    _, pool = helper['parameters']['parameters']
    assignment_node = helper['body']['statements'][1]['expression']
    require(assignment_node['nodeType'] == 'Assignment', 'forker read assignment')
    invocation = assignment_node['rightHandSide']
    require(invocation['nodeType'] == 'FunctionCall', 'forker read call')
    ref(invocation['expression'], target)
    controller = invocation['expression']['expression']
    require(controller['nodeType'] == 'FunctionCall'
            and controller['expression'].get('memberName') == 'forkController', 'forker coordinator')
    universe_call, question_call = invocation['arguments']
    for argument, name in ((universe_call, 'universeId'), (question_call, 'questionId')):
        require(argument['nodeType'] == 'FunctionCall' and argument['expression'].get('memberName') == name,
                f'forker {name} argument')
        ref(argument['expression']['expression'], pool)


def bind_prepare(output, sources, coordinator):
    prepare = named(coordinator, '_prepare', 'FunctionDefinition')
    signature(prepare, ['uint248', 'uint256'], ['uint248'], 'private', 'nonpayable')
    statements = prepare['body']['statements']
    branch, = statements[1]['declarations']
    require(types([branch]) == ['struct SecurityPoolForkCoordinator.Branch'],
            'prepare child alias type')

    pin(UNIVERSE_IDS, sources)
    zoltar = contract(output, ZOLTAR, 'Zoltar')
    select_child = named(zoltar, 'getChildUniverseId', 'FunctionDefinition')
    library = named(output['sources'][UNIVERSE_IDS]['ast']['nodes'],
                    'UniverseIds', 'ContractDefinition')
    child = named(library['nodes'], 'child', 'FunctionDefinition')
    signature(select_child, ['uint248', 'uint256'], ['uint248'], 'public', 'pure')
    signature(child, ['uint248', 'uint256'], ['uint248'], 'internal', 'pure')
    result, = select_child['body']['statements']
    require(result['nodeType'] == 'Return', 'child helper return')
    parent_key, outcome_key = call(result['expression'], library, child)
    parent, outcome = select_child['parameters']['parameters']
    ref(parent_key, parent)
    ref(outcome_key, outcome)
    start, length, _ = map(int, child['body']['src'].split(':'))
    body = sources[UNIVERSE_IDS].encode()[start:start + length].decode()
    require(getter_binding.compact(body) == getter_binding.compact(
        '{ return uint248(uint256(keccak256(abi.encode(universeId, outcomeIndex)))); }'),
        'child key encoding')
    require([p['name'] for p in child['parameters']['parameters']]
            == ['universeId', 'outcomeIndex'], 'child key parameters')


def extract_layout(output, coordinator, build):
    layout = output['contracts'][COORDINATOR]['SecurityPoolForkCoordinator']['storageLayout']
    entries = {entry['label']: entry for entry in layout['storage']}
    branches = entries['branches']
    tree = entries['fixedTree']
    for entry in (branches, tree):
        require(entry['astId'] == named(coordinator, entry['label'], 'VariableDeclaration')['id']
                and entry['offset'] == 0, entry['label'])

    layouts = layout['types']
    mapping = layouts[branches['type']]
    require(mapping['encoding'] == 'mapping' and layouts[mapping['key']]['label'] == 'uint248',
            'branches mapping key')
    branch = layouts[mapping['value']]
    require(branch['label'] == 'struct SecurityPoolForkCoordinator.Branch'
            and branch['encoding'] == 'inplace', 'branches mapping value')
    root = next(entry for entry in branch['members'] if entry['label'] == 'fixedRoot')
    ast_branch = named(coordinator, 'Branch', 'StructDefinition')
    require(root['astId'] == named(ast_branch['members'], 'fixedRoot', 'VariableDeclaration')['id'],
            'fixedRoot compiler declaration')
    require(layouts[root['type']]['label'] == 'uint64'
            and layouts[root['type']]['numberOfBytes'] == '8', 'fixedRoot width')
    require(layouts[tree['type']]['label'] == 'struct SecurityPoolQuestionMap.Store'
            and layouts[tree['type']]['encoding'] == 'inplace', 'fixedTree storage type')

    values = (int(branches['slot']), int(root['slot']), root['offset'], int(tree['slot']))
    require(values == (3, 5, 22, 6), 'production storage offsets')
    relative = dict(layout, storage=[dict(tree, label='questions', slot='0')])
    require(getter_binding.layout_definitions(relative)
            == (build / 'Inv16GetterLayout.lean').read_text(),
            'coordinator fixedTree agrees with the checked getter layout')
    return values


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('solc')
    parser.add_argument('profile', type=Path)
    parser.add_argument('build', type=Path)
    args = parser.parse_args()
    version = subprocess.check_output([args.solc, '--version'], text=True)
    require('0.8.39+commit.ce47f2c8' in version, 'compiler version')
    profile = json.loads(args.profile.read_text())
    for path in (getter_binding.TREE, getter_binding.QUESTION):
        pin(path.removeprefix('solidity/'), profile)
    request = {
        'language': 'Solidity',
        'sources': {path: {'content': source} for path, source in profile.items()},
        'settings': {
            'evmVersion': 'osaka',
            'outputSelection': {
                '*': {'': ['ast']},
                COORDINATOR: {'': ['ast'], 'SecurityPoolForkCoordinator': ['storageLayout']},
            },
        },
    }
    output = json.loads(subprocess.check_output(
        [args.solc, '--standard-json'], input=json.dumps(request), text=True,
    ))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))

    # Reuse the typed edge checks with the current source pin. Only the selected
    # edge constants are compared in Lean with the existing composition build.
    select_edges.BASELINE = BASELINE
    edges = select_edges.select(output, profile)
    coordinator = contract(output, COORDINATOR, 'SecurityPoolForkCoordinator')
    bind_consumer(output, profile, coordinator)
    bind_prepare(output, profile, coordinator)
    branches, root, byte, tree = extract_layout(output, coordinator, args.build)
    lines = [
        'namespace Inv16FreshRoot.CoordinatorStorage.Layout',
        f'def branches : BitVec 256 := {branches}',
        f'def fixedRoot : BitVec 256 := {root}',
        f'def fixedRootByte : Nat := {byte}',
        f'def fixedTree : BitVec 256 := {tree}',
    ]
    for name, value in edges.items():
        lean_type = 'Nat' if isinstance(value, int) else 'Bool'
        lines.append(f'def {name} : {lean_type} := {value}')
    lines.append('end Inv16FreshRoot.CoordinatorStorage.Layout')
    (args.build / 'Inv16CoordinatorStorageLayout.lean').write_text('\n'.join(lines) + '\n')
    print(f'Bound current coordinator AST and storage layout at {BASELINE[:10]}')


if __name__ == '__main__':
    main()
